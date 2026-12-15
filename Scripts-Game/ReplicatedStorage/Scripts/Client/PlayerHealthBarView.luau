-- 玩家头顶 3D 血条视图：复用参考场景贴图并固定绑定 HumanoidRootPart，驱动受伤显隐、掉血缓冲条与低血量脉冲
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local core = ReplicatedStorage:WaitForChild("Core")
local coreClientScripts = core:WaitForChild("Scripts"):WaitForChild("Client")
local UIAdapter = require(coreClientScripts:WaitForChild("UIAdapter"))

local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Lifecycle = require(ReplicatedStorage.Scripts.Shared.LifecycleTool)

local PlayerHealthBarView = {}
PlayerHealthBarView.__index = PlayerHealthBarView

local WHITE_COLOR = Color3.new(1, 1, 1)

type PlayerEntry = {
	player: Player,
	headGui: BillboardGui,
	headFrame: Frame,
	trailMaskFrame: Frame,
	barImageMaskFrame: Frame,
	barImage: ImageLabel,
	valueText: TextLabel,
	charAddedConn: RBXScriptConnection?,
	charRemovingConn: RBXScriptConnection?,
	character: Model?,
	humanoid: Humanoid?,
	rootPart: BasePart?,
	humWaitConn: RBXScriptConnection?,
	rootWaitConn: RBXScriptConnection?,
	healthConn: RBXScriptConnection?,
	maxHealthConn: RBXScriptConnection?,
	diedConn: RBXScriptConnection?,
	targetRatio: number,
	displayRatio: number,
	trailRatio: number,
	trailHoldUntil: number,
	fullHideAt: number?,
	visible: boolean,
	hasDamagedSinceSpawn: boolean,
	lastBarWidth: number,
	lastTrailWidth: number,
	lastBarImage: string,
	lastText: string,
	wasLowPulse: boolean,
}

export type View = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle,
	playerGui: PlayerGui?,
	template: BillboardGui?,
	entries: { [number]: PlayerEntry },
	destroyed: boolean,
}, PlayerHealthBarView))

local function ResolveBarImage(ratio: number): string
	local cfg = Config.PlayerHealthBar
	if ratio > cfg.HighRatio then
		return cfg.BarImageHigh
	elseif ratio > cfg.MediumRatio then
		return cfg.BarImageMedium
	end
	return cfg.BarImageLow
end

local function BindRootPart(entry: PlayerEntry, rootPart: BasePart): ()
	if entry.rootPart == rootPart then
		return
	end
	entry.rootPart = rootPart
	local offsetY = rootPart.Size.Y * 0.5 + Config.PlayerHealthBar.RootOffsetY
	entry.headGui.Adornee = rootPart
	entry.headGui.StudsOffsetWorldSpace = Vector3.new(0, offsetY, 0)
end

local function ApplyBarWidths(entry: PlayerEntry, force: boolean): ()
	local maxWidth = Config.PlayerHealthBar.BarInnerWidth
	local barWidth = math.clamp(math.round(maxWidth * entry.displayRatio), 0, maxWidth)
	local trailWidth = math.clamp(math.round(maxWidth * entry.trailRatio), barWidth, maxWidth)

	if force or barWidth ~= entry.lastBarWidth then
		entry.lastBarWidth = barWidth
		entry.barImageMaskFrame.Size = UDim2.new(0, barWidth, 1, 0)
	end
	if force or trailWidth ~= entry.lastTrailWidth then
		entry.lastTrailWidth = trailWidth
		entry.trailMaskFrame.Size = UDim2.new(0, trailWidth, 1, 0)
	end
end

local function RefreshHealthState(self: View, entry: PlayerEntry, isInitialBind: boolean): ()
	if self.destroyed then
		return
	end
	local hum = entry.humanoid
	if not hum or hum.Health <= 0 or hum:GetState() == Enum.HumanoidStateType.Dead then
		entry.visible = false
		entry.fullHideAt = nil
		entry.targetRatio = 0
		entry.displayRatio = 0
		entry.trailRatio = 0
		entry.headGui.Enabled = false
		if entry.wasLowPulse then
			entry.barImage.ImageColor3 = WHITE_COLOR
			entry.wasLowPulse = false
		end
		ApplyBarWidths(entry, true)
		return
	end

	local cfg = Config.PlayerHealthBar
	local maxHp = math.max(1, hum.MaxHealth)
	local hp = math.clamp(hum.Health, 0, maxHp)
	local newRatio = hp / maxHp
	local prevTargetRatio = entry.targetRatio
	entry.targetRatio = newRatio

	local textStr = tostring(math.max(0, math.floor(hp + 0.0001)))
	if entry.lastText ~= textStr then
		entry.lastText = textStr
		entry.valueText.Text = textStr
	end

	local now = os.clock()
	if hp < maxHp - 0.01 then
		entry.hasDamagedSinceSpawn = true
		entry.visible = true
		entry.fullHideAt = nil

		if isInitialBind then
			entry.displayRatio = newRatio
			entry.trailRatio = newRatio
			ApplyBarWidths(entry, true)
		elseif newRatio < prevTargetRatio - 1e-5 then
			entry.trailRatio = math.max(entry.trailRatio, entry.displayRatio)
			entry.trailHoldUntil = now + cfg.TrailHoldSec
		elseif newRatio > prevTargetRatio + 1e-5 then
			entry.trailRatio = math.max(entry.displayRatio, newRatio)
		end
	else
		if isInitialBind or not entry.hasDamagedSinceSpawn or not entry.visible then
			entry.visible = false
			entry.fullHideAt = nil
			entry.hasDamagedSinceSpawn = false
			entry.displayRatio = 1
			entry.trailRatio = 1
			ApplyBarWidths(entry, true)
		else
			if entry.fullHideAt == nil then
				entry.fullHideAt = now + cfg.FullHideDelaySec
			end
			entry.trailRatio = entry.displayRatio
		end
	end

	local barImg = ResolveBarImage(entry.targetRatio)
	if entry.lastBarImage ~= barImg then
		entry.lastBarImage = barImg
		entry.barImage.Image = barImg
	end
end

local function UnbindCharacter(entry: PlayerEntry): ()
	if entry.humWaitConn then
		entry.humWaitConn:Disconnect()
		entry.humWaitConn = nil
	end
	if entry.rootWaitConn then
		entry.rootWaitConn:Disconnect()
		entry.rootWaitConn = nil
	end
	if entry.healthConn then
		entry.healthConn:Disconnect()
		entry.healthConn = nil
	end
	if entry.maxHealthConn then
		entry.maxHealthConn:Disconnect()
		entry.maxHealthConn = nil
	end
	if entry.diedConn then
		entry.diedConn:Disconnect()
		entry.diedConn = nil
	end
	entry.character = nil
	entry.humanoid = nil
	entry.rootPart = nil
	entry.visible = false
	entry.fullHideAt = nil
	entry.hasDamagedSinceSpawn = false
	entry.headGui.Enabled = false
	entry.headGui.Adornee = nil :: any
	if entry.wasLowPulse then
		entry.barImage.ImageColor3 = WHITE_COLOR
		entry.wasLowPulse = false
	end
end

local function BindCharacter(self: View, entry: PlayerEntry, character: Model): ()
	UnbindCharacter(entry)
	if self.destroyed or character.Parent == nil then
		return
	end
	entry.character = character

	local function HookHumanoid(hum: Humanoid): ()
		if self.destroyed or entry.character ~= character or entry.humanoid == hum then
			return
		end
		entry.humanoid = hum
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			BindRootPart(entry, root)
		elseif not entry.rootWaitConn then
			entry.rootWaitConn = character.ChildAdded:Connect(function(child: Instance)
				if child:IsA("BasePart") and child.Name == "HumanoidRootPart" then
					if entry.rootWaitConn then
						entry.rootWaitConn:Disconnect()
						entry.rootWaitConn = nil
					end
					if entry.character == character and not self.destroyed then
						BindRootPart(entry, child)
					end
				end
			end)
		end

		RefreshHealthState(self, entry, true)

		entry.healthConn = hum.HealthChanged:Connect(function()
			RefreshHealthState(self, entry, false)
		end)
		entry.maxHealthConn = hum:GetPropertyChangedSignal("MaxHealth"):Connect(function()
			RefreshHealthState(self, entry, false)
		end)
		entry.diedConn = hum.Died:Connect(function()
			RefreshHealthState(self, entry, false)
		end)
	end

	local existingHum = character:FindFirstChildOfClass("Humanoid")
	if existingHum then
		HookHumanoid(existingHum)
	else
		entry.humWaitConn = character.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Humanoid") then
				if entry.humWaitConn then
					entry.humWaitConn:Disconnect()
					entry.humWaitConn = nil
				end
				HookHumanoid(child)
			end
		end)
	end
end

local function BindPlayer(self: View, player: Player): ()
	if self.destroyed or self.entries[player.UserId] ~= nil then
		return
	end
	local template = self.template
	local playerGui = self.playerGui
	if not template or not playerGui then
		return
	end

	local headGui = template:Clone()
	headGui.Name = "PlayerHealthBar_" .. tostring(player.UserId)
	headGui.Enabled = false
	headGui.Adornee = nil :: any
	headGui.MaxDistance = Config.PlayerHealthBar.MaxDistance
	headGui.Parent = playerGui

	local headFrame = headGui:FindFirstChild("HeadFrame")
	if not headFrame or not headFrame:IsA("Frame") then
		headGui:Destroy()
		return
	end
	local uiScale = headFrame:FindFirstChild("UIScale")
	local hpBarFrame = headFrame:FindFirstChild("HpBarFrame")
	if not uiScale or not uiScale:IsA("UIScale") or not hpBarFrame or not hpBarFrame:IsA("Frame") then
		headGui:Destroy()
		return
	end
	local trailMaskFrame = hpBarFrame:FindFirstChild("TrailMaskFrame")
	local barImageMaskFrame = hpBarFrame:FindFirstChild("BarImageMaskFrame")
	local valueText = hpBarFrame:FindFirstChild("ValueText")
	if
		not trailMaskFrame
		or not trailMaskFrame:IsA("Frame")
		or not barImageMaskFrame
		or not barImageMaskFrame:IsA("Frame")
		or not valueText
		or not valueText:IsA("TextLabel")
	then
		headGui:Destroy()
		return
	end
	local barImage = barImageMaskFrame:FindFirstChild("BarImage")
	if not barImage or not barImage:IsA("ImageLabel") then
		headGui:Destroy()
		return
	end

	barImage.Image = Config.PlayerHealthBar.BarImageHigh
	barImage.ImageColor3 = WHITE_COLOR
	UIAdapter.AddAdaptiveFrameOfBillboardGui(headFrame, headGui, uiScale)

	local entry: PlayerEntry = {
		player = player,
		headGui = headGui,
		headFrame = headFrame,
		trailMaskFrame = trailMaskFrame,
		barImageMaskFrame = barImageMaskFrame,
		barImage = barImage,
		valueText = valueText,
		charAddedConn = nil,
		charRemovingConn = nil,
		character = nil,
		humanoid = nil,
		rootPart = nil,
		humWaitConn = nil,
		rootWaitConn = nil,
		healthConn = nil,
		maxHealthConn = nil,
		diedConn = nil,
		targetRatio = 1,
		displayRatio = 1,
		trailRatio = 1,
		trailHoldUntil = 0,
		fullHideAt = nil,
		visible = false,
		hasDamagedSinceSpawn = false,
		lastBarWidth = -1,
		lastTrailWidth = -1,
		lastBarImage = Config.PlayerHealthBar.BarImageHigh,
		lastText = "",
		wasLowPulse = false,
	}
	ApplyBarWidths(entry, true)
	self.entries[player.UserId] = entry

	entry.charAddedConn = player.CharacterAdded:Connect(function(character: Model)
		BindCharacter(self, entry, character)
	end)
	entry.charRemovingConn = player.CharacterRemoving:Connect(function(character: Model)
		if entry.character == character then
			UnbindCharacter(entry)
		end
	end)

	if player.Character then
		BindCharacter(self, entry, player.Character)
	end
end

local function UnbindPlayer(self: View, userId: number): ()
	local entry = self.entries[userId]
	if not entry then
		return
	end
	self.entries[userId] = nil
	if entry.charAddedConn then
		entry.charAddedConn:Disconnect()
		entry.charAddedConn = nil
	end
	if entry.charRemovingConn then
		entry.charRemovingConn:Disconnect()
		entry.charRemovingConn = nil
	end
	UnbindCharacter(entry)
	UIAdapter.RemoveAdaptiveFrameOfBillboardGui(entry.headFrame)
	entry.headGui:Destroy()
end

function PlayerHealthBarView.new(): View
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)
	local localPlayer = Players.LocalPlayer
	local playerGui = if localPlayer then localPlayer:FindFirstChildOfClass("PlayerGui") else nil
	if localPlayer and not playerGui then
		local found = localPlayer:WaitForChild("PlayerGui", 5)
		if found and found:IsA("PlayerGui") then
			playerGui = found
		end
	end

	local uiRoot = ReplicatedStorage:FindFirstChild("UI")
	local tplNode = if uiRoot then uiRoot:FindFirstChild("GamePlayerHeadGui") else nil
	local template = if tplNode and tplNode:IsA("BillboardGui") then tplNode else nil
	if not template then
		warn("[PlayerHealthBarView] Missing ReplicatedStorage.UI.GamePlayerHeadGui template")
	end

	local self = setmetatable({
		scope = Lifecycle.new(),
		playerGui = playerGui,
		template = template,
		entries = {},
		destroyed = false,
	}, PlayerHealthBarView)

	if template and playerGui then
		for _, player in Players:GetPlayers() do
			BindPlayer(self, player)
		end
		self.scope:Connect(Players.PlayerAdded:Connect(function(player: Player)
			BindPlayer(self, player)
		end))
		self.scope:Connect(Players.PlayerRemoving:Connect(function(player: Player)
			UnbindPlayer(self, player.UserId)
		end))
	end

	return self
end

function PlayerHealthBarView.Update(self: View, dt: number, hideAllBars: boolean): ()
	if self.destroyed then
		return
	end
	local cfg = Config.PlayerHealthBar
	local now = os.clock()
	local stepDt = math.clamp(dt, 0, 0.1)
	local fillAlpha = 1 - math.exp(-cfg.FillLerpSpeed * stepDt)
	local trailAlpha = 1 - math.exp(-cfg.TrailLerpSpeed * stepDt)

	for _, entry in self.entries do
		local character = entry.character
		local hum = entry.humanoid
		if not character or character.Parent == nil or not hum then
			if entry.headGui.Enabled then
				entry.headGui.Enabled = false
			end
			continue
		end

		if entry.visible and entry.fullHideAt ~= nil and now >= entry.fullHideAt then
			entry.visible = false
			entry.fullHideAt = nil
			entry.hasDamagedSinceSpawn = false
		end

		if not entry.rootPart or entry.rootPart.Parent ~= character then
			local root = character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				BindRootPart(entry, root)
			elseif entry.rootPart ~= nil then
				entry.rootPart = nil
				entry.headGui.Adornee = nil :: any
			end
		end

		local alive = hum.Health > 0 and hum:GetState() ~= Enum.HumanoidStateType.Dead
		local shouldShow = entry.visible and not hideAllBars and alive and entry.rootPart ~= nil
			and not entry.player:GetAttribute("OpeningActive") and not workspace:FindFirstChild("OpeningLocal")

		if entry.headGui.Enabled ~= shouldShow then
			entry.headGui.Enabled = shouldShow
		end

		if math.abs(entry.displayRatio - entry.targetRatio) <= 0.001 then
			entry.displayRatio = entry.targetRatio
		else
			entry.displayRatio += (entry.targetRatio - entry.displayRatio) * fillAlpha
		end

		if entry.trailRatio <= entry.displayRatio then
			entry.trailRatio = entry.displayRatio
		elseif entry.targetRatio >= entry.displayRatio then
			entry.trailRatio = entry.displayRatio
		elseif now >= entry.trailHoldUntil then
			if math.abs(entry.trailRatio - entry.displayRatio) <= 0.001 then
				entry.trailRatio = entry.displayRatio
			else
				entry.trailRatio += (entry.displayRatio - entry.trailRatio) * trailAlpha
			end
		end

		ApplyBarWidths(entry, false)

		local isLow = shouldShow and entry.targetRatio > 0 and entry.targetRatio <= cfg.MediumRatio
		if isLow then
			local pulse = 0.5 + 0.5 * math.sin(now * cfg.LowPulseHz * math.pi * 2)
			entry.barImage.ImageColor3 = WHITE_COLOR:Lerp(cfg.LowPulseTint, pulse)
			entry.wasLowPulse = true
		elseif entry.wasLowPulse then
			entry.barImage.ImageColor3 = WHITE_COLOR
			entry.wasLowPulse = false
		end
	end
end

function PlayerHealthBarView.Destroy(self: View): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self.scope:Destroy()

	local userIds: { number } = {}
	for userId in self.entries do
		table.insert(userIds, userId)
	end
	for _, userId in userIds do
		UnbindPlayer(self, userId)
	end
end

return PlayerHealthBarView
