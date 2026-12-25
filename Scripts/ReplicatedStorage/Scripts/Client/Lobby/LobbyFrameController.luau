-- 大厅 HUD 控制器：挂载 LobbyFrame 模板并同步钻石余额、永久升级入口、入队等待状态条、离开队伍及错误提示
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local NetMsg = require(Shared.NetMsg)
local LifecycleTool = require(Shared.LifecycleTool)
local ProfileRules = require(Shared.PlayerProfileRules)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local UIManager = require(Client.UIManager)
local TextFitting = require(Client.UIManager.TextFitting)

local attr = Config.LobbyTeamAreaAttribute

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
	diamondsLabel: TextLabel?,
	diamondsShadow: TextLabel?,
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
		diamondsLabel = nil,
		diamondsShadow = nil,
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

function Controller.RefreshDiamonds(self: Controller): ()
	local localPlayer = Players.LocalPlayer
	local attrDiamonds = if localPlayer then localPlayer:GetAttribute("Diamonds") else nil
	local diamondData = ClientGameInfo.GetDiamondData()
	local diamonds: number
	if type(attrDiamonds) == "number" then
		diamonds = attrDiamonds
	else
		diamonds = diamondData.diamonds
	end
	local formatted = NumberExtension.FormatBigNumberAA(diamonds)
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
	if self.upgradeRedDot then
		self.upgradeRedDot.Visible = ProfileRules.HasAffordableUpgrade(diamondData)
	end
end

function Controller.ShowNotice(self: Controller, entry: GameTexts.Entry, durationSec: number?): ()
	local banner = self.noticeBanner
	local textLabel = self.noticeBannerText
	if not banner or not textLabel then
		return
	end
	self.noticeToken += 1
	local token = self.noticeToken
	TranslationTool.CustomAutoLocalizeTextLabel(textLabel, entry.source)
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
	if diamondsFrame then
		local dText = diamondsFrame:FindFirstChild("DiamondsText")
		local sText = diamondsFrame:FindFirstChild("ShadowText")
		self.diamondsLabel = if dText and dText:IsA("TextLabel") then dText else nil
		self.diamondsShadow = if sText and sText:IsA("TextLabel") then sText else nil
	end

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
	self.diamondsLabel = nil
	self.diamondsShadow = nil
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
