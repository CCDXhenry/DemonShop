-- 大厅 HUD 控制器：挂载 LobbyFrame 模板并同步钻石余额、永久升级入口、入队等待状态条、离开队伍及错误提示
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local GameSoundTool = require(Shared.GameSoundTool)
local NetMsg = require(Shared.NetMsg)
local LifecycleTool = require(Shared.LifecycleTool)
local ProfileRules = require(Shared.PlayerProfileRules)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local UIManager = require(Client.UIManager)
local TextFitting = require(Client.UIManager.TextFitting)

local attr = Config.LobbyTeamAreaAttribute

local DefaultDiamondIconUri = "rbxassetid://120498687588015"
local DiamondBounceTweenInfo = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

type FlyDiamondParticle = {
	icon: ImageLabel,
	scale: UIScale,
	startPos: Vector2,
	burstPos: Vector2,
	controlPos: Vector2,
	endPos: Vector2,
	burstDuration: number,
	delayAfterBurst: number,
	flyDuration: number,
	elapsed: number,
	arrived: boolean,
}

local Controller = {}
Controller.__index = Controller

export type Controller = typeof(setmetatable({} :: {
	scope: LifecycleTool.Lifecycle?,
	teamAttrScope: LifecycleTool.Lifecycle?,
	gui: ScreenGui?,
	lobbyFrame: Frame?,
	teamStatusFrame: Frame?,
	teamPlayerCountText: TextLabel?,
	teamCountdownText: TextLabel?,
	leaveTeamButton: ImageButton?,
	noticeBanner: Frame?,
	noticeBannerText: TextLabel?,
	diamondsFrame: Frame?,
	diamondsIcon: ImageLabel?,
	diamondsScale: UIScale?,
	diamondsLabel: TextLabel?,
	diamondsShadow: TextLabel?,
	flyLayer: Frame?,
	flyParticles: { FlyDiamondParticle },
	flyConnection: RBXScriptConnection?,
	diamondBounceTween: Tween?,
	diamondHoldToken: number,
	diamondHoldActive: boolean,
	heldDisplayDiamonds: number?,
	lastFlySoundAt: number,
	upgradeButton: ImageButton?,
	upgradeButtonText: TextLabel?,
	upgradeRedDot: GuiObject?,
	upgradeButtonDefaultVisible: boolean,
	shopButton: ImageButton?,
	shopButtonDefaultVisible: boolean,
	quickDebugFrame: Frame?,
	quickPanel: Frame?,
	quickToggleButton: TextButton?,
	addDiamonds10Button: TextButton?,
	addDiamonds100Button: TextButton?,
	noticeToken: number,
}, Controller))

local function HideGameplayHudNodes(gui: ScreenGui): ()
	local center = gui:FindFirstChild("CenterFrame")
	if center then
		for _, name in {
			"DayNightTopFrame",
			"HorrorAlertBanner",
			"BottomButtonsFrame",
			"PaintFrame",
			"ExitPaintButton",
			"ReticleFrame",
			"HitmarkerFrame",
		} do
			local child = center:FindFirstChild(name)
			if child and child:IsA("GuiObject") then
				child.Visible = false
			end
		end
	end
	for _, name in { "HorrorOverlayCanvas", "FogVignetteBackdrop", "RespawnBackdrop", "WipeResetBackdrop", "DamageRedScreen" } do
		local node = gui:FindFirstChild(name)
		if node and node:IsA("GuiObject") then
			node.Visible = false
		end
	end
end

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
		teamAttrScope = nil,
		gui = nil,
		lobbyFrame = nil,
		teamStatusFrame = nil,
		teamPlayerCountText = nil,
		teamCountdownText = nil,
		leaveTeamButton = nil,
		noticeBanner = nil,
		noticeBannerText = nil,
		diamondsFrame = nil,
		diamondsIcon = nil,
		diamondsScale = nil,
		diamondsLabel = nil,
		diamondsShadow = nil,
		flyLayer = nil,
		flyParticles = {},
		flyConnection = nil,
		diamondBounceTween = nil,
		diamondHoldToken = 0,
		diamondHoldActive = false,
		heldDisplayDiamonds = nil,
		lastFlySoundAt = 0,
		upgradeButton = nil,
		upgradeButtonText = nil,
		upgradeRedDot = nil,
		upgradeButtonDefaultVisible = false,
		shopButton = nil,
		shopButtonDefaultVisible = false,
		quickDebugFrame = nil,
		quickPanel = nil,
		quickToggleButton = nil,
		addDiamonds10Button = nil,
		addDiamonds100Button = nil,
		noticeToken = 0,
	}, Controller)
end

local function GetAuthoritativeDiamonds(): number
	local localPlayer = Players.LocalPlayer
	local attrDiamonds = if localPlayer then localPlayer:GetAttribute("Diamonds") else nil
	if type(attrDiamonds) == "number" then
		return math.max(0, math.floor(attrDiamonds))
	end
	return math.max(0, math.floor(ClientGameInfo.GetDiamondData().diamonds))
end

local function SetDisplayedDiamonds(self: Controller, diamonds: number): ()
	local formatted = NumberExtension.FormatBigNumberAA(math.max(0, math.floor(diamonds)))
	if self.diamondsLabel then
		self.diamondsLabel.Text = formatted
		TextFitting.FitTextLabel(self.diamondsLabel)
	end
	if self.diamondsShadow then
		self.diamondsShadow.Text = formatted
		if self.diamondsLabel then
			self.diamondsShadow.TextSize = self.diamondsLabel.TextSize
		end
	end
end

local function GetFlyLayerScale(layer: Frame): number
	local scale = 1
	local current: Instance? = layer
	while current ~= nil do
		local uiScale = current:FindFirstChildOfClass("UIScale")
		if uiScale and uiScale:IsA("UIScale") and uiScale.Scale > 0 then
			scale *= uiScale.Scale
		end
		current = current.Parent
	end
	return math.max(0.01, scale)
end

local function AbsToLayerOffset(layer: Frame, absPos: Vector2): Vector2
	local scale = GetFlyLayerScale(layer)
	return (absPos - layer.AbsolutePosition) / scale
end

local function ClearActiveFlyParticles(self: Controller): ()
	if self.flyConnection then
		self.flyConnection:Disconnect()
		self.flyConnection = nil
	end
	for _, p in self.flyParticles do
		if p.icon.Parent then
			p.icon:Destroy()
		end
	end
	table.clear(self.flyParticles)
end

local function TriggerDiamondBarBounce(self: Controller): ()
	local sc = self.diamondsScale
	if not sc then
		return
	end
	if self.diamondBounceTween then
		self.diamondBounceTween:Cancel()
		self.diamondBounceTween = nil
	end
	sc.Scale = 1.18
	local tw = TweenService:Create(sc, DiamondBounceTweenInfo, { Scale = 1 })
	self.diamondBounceTween = tw
	tw:Play()
end

function Controller.RefreshDiamonds(self: Controller): ()
	local diamondData = ClientGameInfo.GetDiamondData()
	if not self.diamondHoldActive then
		SetDisplayedDiamonds(self, GetAuthoritativeDiamonds())
	end
	if self.upgradeRedDot then
		self.upgradeRedDot.Visible = ProfileRules.HasAffordableUpgrade(diamondData)
	end
end

-- 锁定右侧钻石数字显示，避免领钻请求回包先于飞钻动画触发数字瞬变
function Controller.HoldDiamondDisplay(self: Controller, timeoutSec: number?): ()
	if not self.diamondHoldActive then
		self.heldDisplayDiamonds = GetAuthoritativeDiamonds()
		self.diamondHoldActive = true
	end
	self.diamondHoldToken += 1
	local token = self.diamondHoldToken
	local scope = self.scope
	if scope then
		scope:Delay(timeoutSec or 2.5, function(): ()
			if self.diamondHoldToken == token and self.diamondHoldActive then
				self:ReleaseDiamondDisplay()
			end
		end)
	end
end

function Controller.ReleaseDiamondDisplay(self: Controller): ()
	self.diamondHoldToken += 1
	self.diamondHoldActive = false
	self.heldDisplayDiamonds = nil
	self:RefreshDiamonds()
end

-- 可复用大厅飞钻过渡动画：从指定屏幕绝对坐标爆散并沿二次贝塞尔弧线错峰飞入右侧钻石栏
function Controller.PlayDiamondFlyIn(self: Controller, awarded: number, originAbsolutePos: Vector2?): ()
	local amount = math.max(0, math.floor(awarded))
	local layer = self.flyLayer
	local targetObj: GuiObject? = self.diamondsIcon or self.diamondsFrame
	if amount <= 0 or not layer or not targetObj or not layer.Parent then
		self:ReleaseDiamondDisplay()
		return
	end

	ClearActiveFlyParticles(self)
	self.diamondHoldToken += 1
	local runToken = self.diamondHoldToken
	self.diamondHoldActive = true

	local targetDiamonds = GetAuthoritativeDiamonds()
	local startDiamonds = if self.heldDisplayDiamonds ~= nil
		then math.min(self.heldDisplayDiamonds, math.max(0, targetDiamonds - amount))
		else math.max(0, targetDiamonds - amount)
	if startDiamonds >= targetDiamonds then
		startDiamonds = math.max(0, targetDiamonds - amount)
	end
	SetDisplayedDiamonds(self, startDiamonds)

	local layerScale = GetFlyLayerScale(layer)
	local startAbs = originAbsolutePos or (layer.AbsolutePosition + layer.AbsoluteSize * 0.5)
	local endAbs = targetObj.AbsolutePosition + targetObj.AbsoluteSize * 0.5
	local startLocal = AbsToLayerOffset(layer, startAbs)
	local endLocal = AbsToLayerOffset(layer, endAbs)

	local imageUri = if self.diamondsIcon and self.diamondsIcon.Image ~= ""
		then self.diamondsIcon.Image
		else DefaultDiamondIconUri
	local count = math.clamp(amount, 5, 12)
	local arrivedCount = 0

	for i = 1, count do
		local img = Instance.new("ImageLabel")
		img.Name = "FlyDiamond_" .. tostring(i)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Size = UDim2.fromOffset(48, 48)
		img.Position = UDim2.fromOffset(startLocal.X, startLocal.Y)
		img.BackgroundTransparency = 1
		img.ScaleType = Enum.ScaleType.Fit
		img.Image = imageUri
		img.ZIndex = 205
		img.Parent = layer

		local sc = Instance.new("UIScale")
		sc.Name = "UIScale"
		sc.Scale = 0.35
		sc.Parent = img

		local angle = ((i - 1) / count) * math.pi * 2 + (math.random() - 0.5) * 0.45
		local burstDist = 52 + math.random() * 44
		local burstPos = startLocal + Vector2.new(math.cos(angle) * burstDist, math.sin(angle) * burstDist * 0.8)
		local mid = (burstPos + endLocal) * 0.5
		local perpOffset = (if i % 2 == 0 then -1 else 1) * (55 + math.random() * 75)
		local controlPos = mid + Vector2.new(perpOffset * 0.35, -math.abs(perpOffset) - 30)

		-- Guard against zero layerScale warning
		local _ = layerScale
		table.insert(self.flyParticles, {
			icon = img,
			scale = sc,
			startPos = startLocal,
			burstPos = burstPos,
			controlPos = controlPos,
			endPos = endLocal,
			burstDuration = 0.14,
			delayAfterBurst = (i - 1) * 0.045,
			flyDuration = 0.46 + (i % 3) * 0.06,
			elapsed = 0,
			arrived = false,
		})
	end

	-- 兜底防卡死超时解锁
	if self.scope then
		self.scope:Delay(2.4, function(): ()
			if self.diamondHoldToken == runToken and self.diamondHoldActive then
				ClearActiveFlyParticles(self)
				self:ReleaseDiamondDisplay()
			end
		end)
	end

	self.flyConnection = RunService.Heartbeat:Connect(function(dt: number): ()
		if self.diamondHoldToken ~= runToken then
			ClearActiveFlyParticles(self)
			return
		end
		local activeRemaining = 0
		for _, p in self.flyParticles do
			if p.arrived then
				continue
			end
			p.elapsed += dt
			local tBurst = p.burstDuration
			local tDelayEnd = tBurst + p.delayAfterBurst
			local tFlyEnd = tDelayEnd + p.flyDuration
			if p.elapsed < tBurst then
				local alpha = math.clamp(p.elapsed / tBurst, 0, 1)
				local eased = 1 - (1 - alpha) ^ 3
				local pos = p.startPos:Lerp(p.burstPos, eased)
				p.icon.Position = UDim2.fromOffset(pos.X, pos.Y)
				p.scale.Scale = 0.35 + 0.80 * eased
				activeRemaining += 1
			elseif p.elapsed < tDelayEnd then
				p.icon.Position = UDim2.fromOffset(p.burstPos.X, p.burstPos.Y)
				p.scale.Scale = 1.15
				activeRemaining += 1
			elseif p.elapsed < tFlyEnd then
				local alpha = math.clamp((p.elapsed - tDelayEnd) / p.flyDuration, 0, 1)
				-- 加速汇入二次贝塞尔曲线
				local eased = alpha * alpha * (3 - 2 * alpha)
				local inv = 1 - eased
				local pos = inv * inv * p.burstPos + 2 * inv * eased * p.controlPos + eased * eased * p.endPos
				p.icon.Position = UDim2.fromOffset(pos.X, pos.Y)
				p.scale.Scale = 1.15 - 0.43 * eased
				p.icon.Rotation = math.sin(alpha * math.pi) * 20
				activeRemaining += 1
			else
				p.arrived = true
				p.icon:Destroy()
				arrivedCount += 1
				local shown = math.floor(startDiamonds + amount * (arrivedCount / count))
				SetDisplayedDiamonds(self, shown)
				TriggerDiamondBarBounce(self)
				local now = os.clock()
				if now - self.lastFlySoundAt >= 0.08 then
					self.lastFlySoundAt = now
					GameSoundTool.Play("UIClick")
				end
			end
		end
		if activeRemaining == 0 then
			ClearActiveFlyParticles(self)
			GameSoundTool.Play("UIUpgradeSuccess")
			self:ReleaseDiamondDisplay()
		end
	end)
end

function Controller.ShowNotice(self: Controller, entry: GameTexts.Entry, durationSec: number?, params: { string }?): ()
	local banner = self.noticeBanner
	local textLabel = self.noticeBannerText
	if not banner or not textLabel then
		return
	end
	self.noticeToken += 1
	local token = self.noticeToken
	local textKey: string? = if entry.key ~= "" then entry.key else nil
	TranslationTool.CustomAutoLocalizeTextLabel(textLabel, entry.source, textKey, params)
	banner.Visible = true
	local scope = self.scope
	if scope then
		scope:Delay(durationSec or 2.5, function(): ()
			if self.noticeToken == token and self.noticeBanner then
				self.noticeBanner.Visible = false
			end
		end)
	end
end

local function RefreshTeamStatus(self: Controller, teamModel: Model): ()
	local playerCount = teamModel:GetAttribute(attr.PlayerCount)
	local playerCountLimit = teamModel:GetAttribute(attr.PlayerCountLimit)
	local countdown = teamModel:GetAttribute(attr.Countdown)
	local countNum = if type(playerCount) == "number" then playerCount else 0
	local limitNum = if type(playerCountLimit) == "number" then playerCountLimit else Config.LobbyTeam.PlayerCountLimit
	local countdownNum = if type(countdown) == "number" then math.max(0, math.ceil(countdown)) else 0

	if self.teamPlayerCountText then
		TranslationTool.CustomAutoLocalizeTextLabel(
			self.teamPlayerCountText,
			GameTexts.Lobby.LobbyInTeamStatus.source,
			GameTexts.Lobby.LobbyInTeamStatus.key,
			{ tostring(countNum), tostring(limitNum) }
		)
		TextFitting.FitTextLabel(self.teamPlayerCountText)
	end
	if self.teamCountdownText then
		TranslationTool.CustomAutoLocalizeTextLabel(
			self.teamCountdownText,
			GameTexts.Lobby.LobbyStartCountdown.source,
			GameTexts.Lobby.LobbyStartCountdown.key,
			{ tostring(countdownNum) }
		)
		TextFitting.FitTextLabel(self.teamCountdownText)
	end
end

local function SetLobbyEntryButtonsVisible(self: Controller, visible: boolean): ()
	if self.upgradeButton then
		self.upgradeButton.Visible = if visible then self.upgradeButtonDefaultVisible else false
	end
	if self.shopButton then
		self.shopButton.Visible = if visible then self.shopButtonDefaultVisible else false
	end
end

function Controller.SetJoinedTeam(self: Controller, teamAreaIndex: number?, isTeleporting: boolean?): ()
	if self.teamAttrScope then
		self.teamAttrScope:Destroy()
		self.teamAttrScope = nil
	end
	if not self.teamStatusFrame then
		return
	end
	if not teamAreaIndex then
		self.teamStatusFrame.Visible = false
		if isTeleporting ~= true then
			SetLobbyEntryButtonsVisible(self, true)
		end
		return
	end
	local yard = workspace:FindFirstChild("CyberpunkBackground")
	local folder = if yard then yard:FindFirstChild("TeamZones") else nil
	local model = if folder then folder:FindFirstChild("TeamZone" .. tostring(teamAreaIndex)) else nil
	if not model or not model:IsA("Model") then
		self.teamStatusFrame.Visible = false
		SetLobbyEntryButtonsVisible(self, true)
		return
	end

	SetLobbyEntryButtonsVisible(self, false)
	local attrScope = LifecycleTool.new()
	self.teamAttrScope = attrScope
	self.teamStatusFrame.Visible = true
	RefreshTeamStatus(self, model)

	for _, key in { attr.PlayerCount, attr.PlayerCountLimit, attr.Countdown } do
		attrScope:Connect(model:GetAttributeChangedSignal(key):Connect(function(): ()
			RefreshTeamStatus(self, model)
		end))
	end

	local leaveRequested = false
	attrScope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean): ()
		if gameProcessed or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.X and self.teamStatusFrame and self.teamStatusFrame.Visible and not leaveRequested then
			leaveRequested = true
			NetMsg.FireRequestLeaveTeam()
		end
	end))
end

function Controller.Init(self: Controller, gui: ScreenGui): ()
	if self.scope then
		return
	end
	local scope = LifecycleTool.new()
	self.scope = scope
	self.gui = gui

	HideGameplayHudNodes(gui)

	local center = gui:WaitForChild("CenterFrame") :: Frame
	local lobbyFrame = UIManager.CreateFrame("LobbyFrame", center, 30)
	self.lobbyFrame = lobbyFrame
	scope:Own(lobbyFrame)

	local teamStatus = lobbyFrame:FindFirstChild("TeamStatusFrame")
	self.teamStatusFrame = if teamStatus and teamStatus:IsA("Frame") then teamStatus else nil
	if self.teamStatusFrame then
		self.teamStatusFrame.Visible = false
		local countLabel = self.teamStatusFrame:FindFirstChild("PlayerCountText", true)
		self.teamPlayerCountText = if countLabel and countLabel:IsA("TextLabel") then countLabel else nil
		local cdLabel = self.teamStatusFrame:FindFirstChild("CountdownText", true)
		self.teamCountdownText = if cdLabel and cdLabel:IsA("TextLabel") then cdLabel else nil
		local leaveBtn = self.teamStatusFrame:FindFirstChild("LeaveTeamButton", true)
		self.leaveTeamButton = if leaveBtn and leaveBtn:IsA("ImageButton") then leaveBtn else nil
		if self.leaveTeamButton then
			scope:Connect(self.leaveTeamButton.Activated:Connect(function(): ()
				NetMsg.FireRequestLeaveTeam()
			end))
		end
	end

	local banner = lobbyFrame:FindFirstChild("LobbyNoticeBanner")
	self.noticeBanner = if banner and banner:IsA("Frame") then banner else nil
	if self.noticeBanner then
		self.noticeBanner.Visible = false
		local bannerLabel = self.noticeBanner:FindFirstChild("NoticeText", true)
		self.noticeBannerText = if bannerLabel and bannerLabel:IsA("TextLabel") then bannerLabel else nil
	end

	local overlay = gui:FindFirstChild("OverlayCanvas")
	local coinsFrame = if overlay then overlay:FindFirstChild("CoinsFrame") else nil
	if coinsFrame and coinsFrame:IsA("GuiObject") then
		coinsFrame.Visible = false
	end

	local diamondsFrame = lobbyFrame:FindFirstChild("DiamondsFrame")
	self.diamondsFrame = if diamondsFrame and diamondsFrame:IsA("Frame") then diamondsFrame else nil
	if self.diamondsFrame then
		local dIcon = self.diamondsFrame:FindFirstChild("DiamondIcon")
		self.diamondsIcon = if dIcon and dIcon:IsA("ImageLabel") then dIcon else nil
		local existingScale = self.diamondsFrame:FindFirstChildOfClass("UIScale")
		if existingScale and existingScale:IsA("UIScale") then
			self.diamondsScale = existingScale
		else
			local sc = Instance.new("UIScale")
			sc.Name = "UIScale"
			sc.Scale = 1
			sc.Parent = self.diamondsFrame
			self.diamondsScale = sc
		end
		local dText = self.diamondsFrame:FindFirstChild("DiamondsText")
		local sText = self.diamondsFrame:FindFirstChild("ShadowText")
		self.diamondsLabel = if dText and dText:IsA("TextLabel") then dText else nil
		self.diamondsShadow = if sText and sText:IsA("TextLabel") then sText else nil
	end

	-- 跨窗口高层飞钻动画容器（挂在 OverlayCanvas 下避免被窗口裁剪或遮挡）
	local flyParent: Instance = if overlay and overlay:IsA("GuiObject") then overlay else center
	local flyLayer = Instance.new("Frame")
	flyLayer.Name = "DiamondFlyLayer"
	flyLayer.AnchorPoint = Vector2.new(0.5, 0.5)
	flyLayer.Position = UDim2.fromScale(0.5, 0.5)
	flyLayer.Size = UDim2.fromScale(1, 1)
	flyLayer.BackgroundTransparency = 1
	flyLayer.BorderSizePixel = 0
	flyLayer.Active = false
	flyLayer.ZIndex = 200
	flyLayer.Parent = flyParent
	self.flyLayer = flyLayer
	scope:Own(flyLayer)

	local upgradeBtn = lobbyFrame:FindFirstChild("PermanentUpgradeButton")
	self.upgradeButton = if upgradeBtn and upgradeBtn:IsA("ImageButton") then upgradeBtn else nil
	if self.upgradeButton then
		self.upgradeButtonDefaultVisible = self.upgradeButton.Visible
		local btnLabel = self.upgradeButton:FindFirstChild("ButtonText", true)
		self.upgradeButtonText = if btnLabel and btnLabel:IsA("TextLabel") then btnLabel else nil
		if self.upgradeButtonText then
			TranslationTool.CustomAutoLocalizeTextLabel(
				self.upgradeButtonText,
				GameTexts.DiamondUpgrade.LobbyPermanentUpgradeBtn.source,
				GameTexts.DiamondUpgrade.LobbyPermanentUpgradeBtn.key
			)
			TextFitting.FitTextLabel(self.upgradeButtonText)
		end
		local dot = self.upgradeButton:FindFirstChild("RedDot", true)
		self.upgradeRedDot = if dot and dot:IsA("GuiObject") then dot else nil
		scope:Connect(self.upgradeButton.Activated:Connect(function(): ()
			UIManager.SwitchWindowShowing(Config.WindowId.PermanentUpgrade)
		end))
	end

	local shopBtn = lobbyFrame:FindFirstChild("PermanentShopButton")
	self.shopButton = if shopBtn and shopBtn:IsA("ImageButton") then shopBtn else nil
	if self.shopButton then
		self.shopButtonDefaultVisible = self.shopButton.Visible
		scope:Connect(self.shopButton.Activated:Connect(function(): ()
			UIManager.SwitchWindowShowing(Config.WindowId.PermanentShop)
		end))
	end

	local quickDebug = lobbyFrame:FindFirstChild("LobbyQuickDebugFrame")
	self.quickDebugFrame = if quickDebug and quickDebug:IsA("Frame") then quickDebug else nil
	if self.quickDebugFrame then
		local isProduction = not RunService:IsStudio() and Config.GameId > 0 and game.GameId == Config.GameId
		if isProduction then
			self.quickDebugFrame.Visible = false
		else
			self.quickDebugFrame.Visible = true
			local quickPanel = self.quickDebugFrame:FindFirstChild("QuickPanel")
			self.quickPanel = if quickPanel and quickPanel:IsA("Frame") then quickPanel else nil
			if self.quickPanel then
				self.quickPanel.Visible = false
			end
			local toggleBtn = self.quickDebugFrame:FindFirstChild("ToggleButton")
			self.quickToggleButton = if toggleBtn and toggleBtn:IsA("TextButton") then toggleBtn else nil
			if self.quickToggleButton then
				scope:Connect(self.quickToggleButton.Activated:Connect(function(): ()
					if self.quickPanel then
						self.quickPanel.Visible = not self.quickPanel.Visible
					end
				end))
			end
			local btn10 = self.quickDebugFrame:FindFirstChild("AddDiamonds10Button", true)
			self.addDiamonds10Button = if btn10 and btn10:IsA("TextButton") then btn10 else nil
			if self.addDiamonds10Button then
				scope:Connect(self.addDiamonds10Button.Activated:Connect(function(): ()
					NetMsg.FireRequestDebugAddDiamonds(10)
				end))
			end
			local btn100 = self.quickDebugFrame:FindFirstChild("AddDiamonds100Button", true)
			self.addDiamonds100Button = if btn100 and btn100:IsA("TextButton") then btn100 else nil
			if self.addDiamonds100Button then
				scope:Connect(self.addDiamonds100Button.Activated:Connect(function(): ()
					NetMsg.FireRequestDebugAddDiamonds(100)
				end))
			end
		end
	end

	scope:Connect(NetMsg.ConnectNotifyPermanentDataUpdated(function(_, noticeTextId: string?, noticeArgs: { string }?): ()
		if not noticeTextId then
			return
		end
		local entry = (GameTexts.GetEntry :: (string) -> GameTexts.Entry?)(noticeTextId)
		if not entry then
			return
		end
		local textLabel = self.noticeBannerText
		local banner = self.noticeBanner
		if not banner or not textLabel then
			return
		end
		self.noticeToken += 1
		local token = self.noticeToken
		if noticeArgs then
			TranslationTool.CustomAutoLocalizeTextLabel(textLabel, entry.source, entry.key, noticeArgs)
		else
			TranslationTool.CustomAutoLocalizeTextLabel(textLabel, entry.source)
		end
		banner.Visible = true
		scope:Delay(3.0, function(): ()
			if self.noticeToken == token and self.noticeBanner then
				self.noticeBanner.Visible = false
			end
		end)
	end))

	scope:Connect(ClientMsg.ConnectLocalPlayerInfoInit(function(): ()
		self:RefreshDiamonds()
	end))
	scope:Connect(ClientMsg.ConnectLocalDiamondDataChanged(function(): ()
		self:RefreshDiamonds()
	end))
	local localPlayer = Players.LocalPlayer
	if localPlayer then
		scope:Connect(localPlayer:GetAttributeChangedSignal("Diamonds"):Connect(function(): ()
			self:RefreshDiamonds()
		end))
	end
	self:RefreshDiamonds()
end

function Controller.Destroy(self: Controller): ()
	ClearActiveFlyParticles(self)
	if self.diamondBounceTween then
		self.diamondBounceTween:Cancel()
		self.diamondBounceTween = nil
	end
	if self.teamAttrScope then
		self.teamAttrScope:Destroy()
		self.teamAttrScope = nil
	end
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	self.gui = nil
	self.lobbyFrame = nil
	self.teamStatusFrame = nil
	self.teamPlayerCountText = nil
	self.teamCountdownText = nil
	self.leaveTeamButton = nil
	self.noticeBanner = nil
	self.noticeBannerText = nil
	self.diamondsFrame = nil
	self.diamondsIcon = nil
	self.diamondsScale = nil
	self.diamondsLabel = nil
	self.diamondsShadow = nil
	self.flyLayer = nil
	self.diamondHoldActive = false
	self.heldDisplayDiamonds = nil
	self.upgradeButton = nil
	self.upgradeButtonText = nil
	self.upgradeRedDot = nil
	self.upgradeButtonDefaultVisible = false
	self.shopButton = nil
	self.shopButtonDefaultVisible = false
	self.quickDebugFrame = nil
	self.quickPanel = nil
	self.quickToggleButton = nil
	self.addDiamonds10Button = nil
	self.addDiamonds100Button = nil
end

return Controller
