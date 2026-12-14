-- 大厅 HUD 控制器：挂载 LobbyFrame 模板并同步金币显示、入队等待状态条、离开队伍及错误提示
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local NetMsg = require(Shared.NetMsg)
local LifecycleTool = require(Shared.LifecycleTool)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local UIManager = require(Client.UIManager)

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
	coinsLabel: TextLabel?,
	coinsShadow: TextLabel?,
	shopButton: ImageButton?,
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
		coinsLabel = nil,
		coinsShadow = nil,
		shopButton = nil,
		noticeToken = 0,
	}, Controller)
end

function Controller.RefreshCoins(self: Controller): ()
	local localPlayer = Players.LocalPlayer
	local attrCoins = if localPlayer then localPlayer:GetAttribute("Coins") else nil
	local coins: number
	if type(attrCoins) == "number" then
		coins = attrCoins
	else
		local info = ClientGameInfo.GetLocalPlayerInfo()
		coins = if info then info.coins else 0
	end
	local formatted = NumberExtension.FormatBigNumberAA(coins)
	if self.coinsLabel then
		self.coinsLabel.Text = formatted
	end
	if self.coinsShadow then
		self.coinsShadow.Text = formatted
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
	end
	if self.teamCountdownText then
		TranslationTool.CustomAutoLocalizeTextLabel(
			self.teamCountdownText,
			GameTexts.Lobby.LobbyStartCountdown.source,
			GameTexts.Lobby.LobbyStartCountdown.key,
			{ tostring(countdownNum) }
		)
	end
end

function Controller.SetJoinedTeam(self: Controller, teamAreaIndex: number?): ()
	if self.teamAttrScope then
		self.teamAttrScope:Destroy()
		self.teamAttrScope = nil
	end
	if not self.teamStatusFrame then
		return
	end
	if not teamAreaIndex then
		self.teamStatusFrame.Visible = false
		return
	end
	local folder = workspace:FindFirstChild("TeamAreas")
	local model = if folder then folder:FindFirstChild("TeamArea" .. tostring(teamAreaIndex)) else nil
	if not model or not model:IsA("Model") then
		self.teamStatusFrame.Visible = false
		return
	end

	local attrScope = LifecycleTool.new()
	self.teamAttrScope = attrScope
	self.teamStatusFrame.Visible = true
	RefreshTeamStatus(self, model)

	for _, key in { attr.PlayerCount, attr.PlayerCountLimit, attr.Countdown } do
		attrScope:Connect(model:GetAttributeChangedSignal(key):Connect(function(): ()
			RefreshTeamStatus(self, model)
		end))
	end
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
	if coinsFrame then
		local coinsText = coinsFrame:FindFirstChild("CoinsText")
		local shadowText = coinsFrame:FindFirstChild("ShadowText")
		self.coinsLabel = if coinsText and coinsText:IsA("TextLabel") then coinsText else nil
		self.coinsShadow = if shadowText and shadowText:IsA("TextLabel") then shadowText else nil
	end

	local shopBtn = lobbyFrame:FindFirstChild("PermanentShopButton")
	self.shopButton = if shopBtn and shopBtn:IsA("ImageButton") then shopBtn else nil
	if self.shopButton then
		scope:Connect(self.shopButton.Activated:Connect(function(): ()
			UIManager.SwitchWindowShowing(Config.WindowId.PermanentShop)
		end))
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
		self:RefreshCoins()
	end))
	local localPlayer = Players.LocalPlayer
	if localPlayer then
		scope:Connect(localPlayer:GetAttributeChangedSignal("Coins"):Connect(function(): ()
			self:RefreshCoins()
		end))
	end
	self:RefreshCoins()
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
	self.coinsLabel = nil
	self.coinsShadow = nil
	self.shopButton = nil
end

return Controller
