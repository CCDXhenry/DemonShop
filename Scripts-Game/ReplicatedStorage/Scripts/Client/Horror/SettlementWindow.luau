-- 局内胜利与失败团队结算弹窗控制器：展示团队成绩、在队队友列表、Roblox 加好友及同队再次挑战投票与重置
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local HorrorNet = require(Shared.HorrorNet)
local HorrorTypes = require(Shared.HorrorTypes)
local NetMsg = require(Shared.NetMsg)
local SettlementRules = require(Shared.SettlementRules)

local Client = script.Parent.Parent
local UIManagerModule = Client:WaitForChild("UIManager")
local TextFitting = require(UIManagerModule:WaitForChild("TextFitting"))
local UIActions = require(UIManagerModule:WaitForChild("UIActions"))
local WindowBase = require(UIManagerModule:WaitForChild("WindowBase"))

type WindowBase = WindowBase.WindowBase
type UIActions = UIActions.UIActions

type FriendRelationState = "None" | "Requested" | "Friends"

type TeammateCardEntry = {
	userId: number,
	frame: Frame,
	avatarImage: ImageLabel,
	agreedBadge: Frame,
	nameLabel: TextLabel,
	friendBtn: ImageButton,
	friendVis: Frame?,
	friendLabel: TextLabel,
	friendState: FriendRelationState,
	friendRequestedAt: number,
	checkingFriend: boolean,
}

export type SettlementWindow = WindowBase & {
	panelFrame: Frame,
	skullIcon: ImageLabel,
	titleLabel: TextLabel,
	daysLabel: TextLabel,
	daysValue: TextLabel,
	timeLabel: TextLabel,
	timeValue: TextLabel,
	producedLabel: TextLabel,
	producedValue: TextLabel,
	teammatesCard: Frame,
	teammatesTitleLabel: TextLabel,
	teammatesRow: GuiObject,
	teammateCardTemplate: Frame,
	diamondBar: Frame?,
	diamondIcon: ImageLabel?,
	diamondRewardLabel: TextLabel?,
	diamondRetryButton: ImageButton?,
	diamondRetryLabel: TextLabel?,
	diamondSyncStartedAt: number?,
	buttonsRow: Frame,
	lobbyButton: ImageButton,
	lobbyLabel: TextLabel,
	rematchButton: ImageButton,
	rematchVis: Frame?,
	rematchMainText: TextLabel,
	rematchSubText: TextLabel,
	resettingBar: Frame,
	resettingText: TextLabel,
	errorText: TextLabel,
	cardsByUserId: { [number]: TeammateCardEntry },
	cardOrder: { number },
	snapshot: HorrorTypes.SettlementSnapshot?,
	serverOffset: number,
	votePending: boolean,
	votePendingAt: number,
	lobbyPending: boolean,
	lobbyPendingAt: number,
	resetStartedAt: number?,
	lastTimerDisplaySec: number?,
	lastFriendPollAt: number,
	errorMessageId: GameTexts.TextId?,
	destroyed: boolean,
}

local SettlementWindow = {}
setmetatable(SettlementWindow, WindowBase)
SettlementWindow.__index = SettlementWindow

local COLOR_VICTORY_GOLD = Color3.fromRGB(255, 214, 66)
local COLOR_DEFEAT_RED = Color3.fromRGB(255, 76, 86)
local VICTORY_MODAL_TRANSPARENCY = 0.8
local DEFEAT_MODAL_TRANSPARENCY = 0.4

local COLOR_BTN_VICTORY_BG = Color3.fromRGB(255, 190, 40)
local COLOR_BTN_VICTORY_STROKE = Color3.fromRGB(110, 48, 16)
local COLOR_BTN_VICTORY_SUB = Color3.fromRGB(255, 244, 210)

local COLOR_BTN_DEFEAT_BG = Color3.fromRGB(246, 68, 84)
local COLOR_BTN_DEFEAT_STROKE = Color3.fromRGB(110, 22, 34)
local COLOR_BTN_DEFEAT_SUB = Color3.fromRGB(255, 224, 226)

local COLOR_BTN_AGREED_STROKE = Color3.fromRGB(110, 245, 165)

local COLOR_FRIEND_ADD_BG = Color3.fromRGB(72, 194, 58)
local COLOR_FRIEND_ADD_STROKE = Color3.fromRGB(36, 98, 28)
local COLOR_FRIEND_REQ_BG = Color3.fromRGB(72, 128, 178)
local COLOR_FRIEND_REQ_STROKE = Color3.fromRGB(38, 72, 108)
local COLOR_FRIEND_DONE_BG = Color3.fromRGB(98, 82, 128)
local COLOR_FRIEND_DONE_STROKE = Color3.fromRGB(58, 44, 82)

local activeWindow: SettlementWindow? = nil
local cachedSnapshot: HorrorTypes.SettlementSnapshot? = nil
local cachedServerOffset = 0
local avatarCache: { [number]: string } = {}
local displayNameCache: { [number]: string } = {}

local function FormatText(entry: GameTexts.Entry, args: { string }?): string
	if args and #args > 0 then
		return TranslationTool.FormatByKey(entry.source, entry.key, args)
	end
	if entry.key ~= "" then
		return TranslationTool.FormatByKey(entry.source, entry.key, {})
	end
	return entry.source
end

local function SetFittedText(label: TextLabel, entry: GameTexts.Entry, args: { string }?): ()
	label.Text = FormatText(entry, args)
	TextFitting.FitTextLabel(label)
end

local function SetButtonEnabled(btn: ImageButton, enabled: boolean): ()
	btn.Active = enabled
	btn.Interactable = enabled
end

local function SyncModalBackdrop(self: SettlementWindow, isVictory: boolean): ()
	local screenGui = self.frame:FindFirstAncestorOfClass("ScreenGui")
	if not screenGui then
		return
	end
	local modalBtn = screenGui:FindFirstChild("ModalButton")
	if modalBtn and modalBtn:IsA("GuiButton") then
		modalBtn.BackgroundTransparency = if isVictory then VICTORY_MODAL_TRANSPARENCY else DEFEAT_MODAL_TRANSPARENCY
	end
end

local function ApplyFriendButtonVisual(card: TeammateCardEntry, locked: boolean): ()
	local state = card.friendState
	local bg = COLOR_FRIEND_ADD_BG
	local strokeColor = COLOR_FRIEND_ADD_STROKE
	local entry = GameTexts.Settlement.SettlementAddFriend
	local canClick = not locked

	if state == "Friends" then
		bg = COLOR_FRIEND_DONE_BG
		strokeColor = COLOR_FRIEND_DONE_STROKE
		entry = GameTexts.Settlement.SettlementAlreadyFriend
		canClick = false
	elseif state == "Requested" then
		bg = COLOR_FRIEND_REQ_BG
		strokeColor = COLOR_FRIEND_REQ_STROKE
		entry = GameTexts.Settlement.SettlementRequestSent
		canClick = not locked
	end

	if card.friendVis then
		card.friendVis.BackgroundColor3 = bg
		local st = card.friendVis:FindFirstChildOfClass("UIStroke")
		if st then
			st.Color = strokeColor
		end
	end
	SetFittedText(card.friendLabel, entry)
	SetButtonEnabled(card.friendBtn, canClick)
end

local function CheckTeammateFriendStatus(self: SettlementWindow, card: TeammateCardEntry): ()
	if card.checkingFriend or card.friendState == "Friends" then
		return
	end
	local uid = card.userId
	card.checkingFriend = true
	task.spawn(function(): ()
		local lp = Players.LocalPlayer
		local isFriend = false
		if lp and uid > 0 then
			local ok, res = pcall(function(): boolean
				return lp:IsFriendsWith(uid)
			end)
			if ok then
				isFriend = res == true
			end
		end
		if not self.destroyed and self.cardsByUserId[uid] == card then
			card.checkingFriend = false
			if isFriend then
				card.friendState = "Friends"
			elseif card.friendState == "Friends" then
				card.friendState = "None"
			end
			local locked = self.snapshot ~= nil and self.snapshot.stage == "Resetting"
			ApplyFriendButtonVisual(card, locked)
		end
	end)
end

local function RefreshTeammateProfile(self: SettlementWindow, card: TeammateCardEntry): ()
	local uid = card.userId
	local online = Players:GetPlayerByUserId(uid)
	if online then
		displayNameCache[uid] = online.DisplayName
	end

	local knownName = displayNameCache[uid]
	if knownName then
		card.nameLabel.Text = knownName
		TextFitting.FitTextLabel(card.nameLabel)
	else
		SetFittedText(card.nameLabel, GameTexts.Settlement.SettlementFallbackPlayerName, { tostring(uid) })
		task.spawn(function(): ()
			local ok, resolved = pcall(function(): string
				return Players:GetNameFromUserIdAsync(uid)
			end)
			if ok and typeof(resolved) == "string" and resolved ~= "" then
				displayNameCache[uid] = resolved
				if not self.destroyed and self.cardsByUserId[uid] == card then
					card.nameLabel.Text = resolved
					TextFitting.FitTextLabel(card.nameLabel)
				end
			end
		end)
	end

	local cachedAvatar = avatarCache[uid]
	if cachedAvatar then
		card.avatarImage.Image = cachedAvatar
	else
		task.spawn(function(): ()
			local ok, thumb, ready = pcall(function(): (string, boolean)
				return Players:GetUserThumbnailAsync(uid, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size180x180)
			end)
			if ok and ready and typeof(thumb) == "string" and thumb ~= "" then
				avatarCache[uid] = thumb
				if not self.destroyed and self.cardsByUserId[uid] == card then
					card.avatarImage.Image = thumb
				end
			end
		end)
	end

	CheckTeammateFriendStatus(self, card)
end

local function SyncTeammates(self: SettlementWindow, teammateIds: { number }, agreedSet: { [number]: boolean }, locked: boolean): ()
	local keepSet: { [number]: boolean } = {}
	for _, uid in teammateIds do
		keepSet[uid] = true
	end

	for uid, card in self.cardsByUserId do
		if not keepSet[uid] then
			card.frame:Destroy()
			self.cardsByUserId[uid] = nil
		end
	end

	self.cardOrder = table.clone(teammateIds)
	for index, uid in teammateIds do
		local card = self.cardsByUserId[uid]
		if not card then
			local frame = self.teammateCardTemplate:Clone()
			frame.Name = "Teammate_" .. tostring(uid)
			frame.Visible = true
			frame.Parent = self.teammatesRow

			local avatarBox = frame:FindFirstChild("AvatarBox")
			local avatarImg = (if avatarBox then avatarBox:FindFirstChild("AvatarImage") else nil) :: ImageLabel
			local agreedBadge = (if avatarBox then avatarBox:FindFirstChild("AgreedBadge") else nil) :: Frame
			local nameLabel = frame:FindFirstChild("NameText") :: TextLabel
			local friendBtn = frame:FindFirstChild("FriendButton") :: ImageButton
			local friendVis = friendBtn:FindFirstChild("VisualFrame")
			local friendLabel = (if friendVis then friendVis:FindFirstChild("ButtonLabel") else friendBtn:FindFirstChild("ButtonLabel")) :: TextLabel

			local newCard: TeammateCardEntry = {
				userId = uid,
				frame = frame,
				avatarImage = avatarImg,
				agreedBadge = agreedBadge,
				nameLabel = nameLabel,
				friendBtn = friendBtn,
				friendVis = if friendVis and friendVis:IsA("Frame") then friendVis else nil,
				friendLabel = friendLabel,
				friendState = "None",
				friendRequestedAt = 0,
				checkingFriend = false,
			}
			self.cardsByUserId[uid] = newCard

			self.scope:Connect(friendBtn.Activated:Connect(function(): ()
				if self.destroyed or newCard.friendState == "Friends" then
					return
				end
				if newCard.friendState == "Requested" and os.clock() - newCard.friendRequestedAt < 2.0 then
					return
				end
				if self.snapshot and self.snapshot.stage == "Resetting" then
					return
				end
				local target = Players:GetPlayerByUserId(uid)
				if not target then
					return
				end
				local ok, err = pcall(function(): boolean
					StarterGui:SetCore("PromptSendFriendRequest", target)
					return true
				end)
				if ok then
					newCard.friendState = "Requested"
					newCard.friendRequestedAt = os.clock()
					local lockedNow = self.snapshot ~= nil and self.snapshot.stage == "Resetting"
					ApplyFriendButtonVisual(newCard, lockedNow)
				else
					warn("[SettlementWindow] PromptSendFriendRequest failed:", err)
				end
			end))

			RefreshTeammateProfile(self, newCard)
			card = newCard
		end

		local resolvedCard = card :: TeammateCardEntry
		resolvedCard.frame.LayoutOrder = index
		resolvedCard.agreedBadge.Visible = agreedSet[uid] == true
		ApplyFriendButtonVisual(resolvedCard, locked)
	end
end

local function RefreshRematchButtonText(self: SettlementWindow, snap: HorrorTypes.SettlementSnapshot, agreedSet: { [number]: boolean }): ()
	local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
	local totalMembers = #snap.memberUserIds
	local isSolo = totalMembers <= 1
	local isVictory = snap.outcome == "Victory"
	local localAgreed = agreedSet[localUserId] == true

	if isSolo then
		self.rematchSubText.Visible = false
		self.rematchMainText.Position = UDim2.fromScale(0.5, 0.5)
		self.rematchMainText.AnchorPoint = Vector2.new(0.5, 0.5)
		SetFittedText(self.rematchMainText, GameTexts.Settlement.SettlementRematchSolo)
	else
		self.rematchSubText.Visible = true
		self.rematchMainText.Position = UDim2.new(0.5, 0, 0, 8)
		self.rematchMainText.AnchorPoint = Vector2.new(0.5, 0)
		local mainEntry = if localAgreed then GameTexts.Settlement.SettlementCancelVote else GameTexts.Settlement.SettlementRematch
		SetFittedText(self.rematchMainText, mainEntry)

		local agreedCount = #snap.agreedUserIds
		if snap.countdownEndsAt ~= nil then
			local now = workspace:GetServerTimeNow() + self.serverOffset
			local rem = math.max(0, math.ceil(snap.countdownEndsAt - now))
			self.lastTimerDisplaySec = rem
			SetFittedText(self.rematchSubText, GameTexts.Settlement.SettlementVoteCountTimer, {
				tostring(agreedCount),
				tostring(totalMembers),
				tostring(rem),
			})
		else
			self.lastTimerDisplaySec = nil
			SetFittedText(self.rematchSubText, GameTexts.Settlement.SettlementVoteCount, {
				tostring(agreedCount),
				tostring(totalMembers),
			})
		end
	end

	if self.rematchVis then
		self.rematchVis.BackgroundColor3 = if isVictory then COLOR_BTN_VICTORY_BG else COLOR_BTN_DEFEAT_BG
		local stroke = self.rematchVis:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if localAgreed and not isSolo
				then COLOR_BTN_AGREED_STROKE
				elseif isVictory then COLOR_BTN_VICTORY_STROKE
				else COLOR_BTN_DEFEAT_STROKE
		end
	end
	self.rematchSubText.TextColor3 = if isVictory then COLOR_BTN_VICTORY_SUB else COLOR_BTN_DEFEAT_SUB
end

local function ApplySnapshot(self: SettlementWindow, snap: HorrorTypes.SettlementSnapshot): ()
	self.snapshot = snap
	self.votePending = false

	local isVictory = snap.outcome == "Victory"
	SyncModalBackdrop(self, isVictory)
	local skullId = if isVictory then Config.Horror.Settlement.WinSkullIcon else Config.Horror.Settlement.FailSkullIcon
	if skullId ~= "" then
		self.skullIcon.Image = skullId
	end
	self.titleLabel.TextColor3 = if isVictory then COLOR_VICTORY_GOLD else COLOR_DEFEAT_RED
	SetFittedText(
		self.titleLabel,
		if isVictory then GameTexts.Settlement.SettlementVictoryTitle else GameTexts.Settlement.SettlementDefeatTitle
	)

	SetFittedText(self.daysLabel, GameTexts.Settlement.SettlementDaysLabel)
	SetFittedText(self.daysValue, GameTexts.Settlement.SettlementDaysValue, { tostring(snap.survivedDays) })
	SetFittedText(self.timeLabel, GameTexts.Settlement.SettlementTimeLabel)
	self.timeValue.Text = SettlementRules.FormatDuration(snap.durationSeconds)
	TextFitting.FitTextLabel(self.timeValue)
	SetFittedText(self.producedLabel, GameTexts.Settlement.SettlementProducedLabel)
	SetFittedText(self.producedValue, GameTexts.Settlement.SettlementProducedValue, { tostring(snap.producedCount) })
	SetFittedText(self.teammatesTitleLabel, GameTexts.Settlement.SettlementTeammatesTitle)
	SetFittedText(self.lobbyLabel, GameTexts.Settlement.SettlementReturnLobby)

	if self.diamondBar and self.diamondRewardLabel then
		local syncState = snap.rewardSyncState or "Syncing"
		if syncState == "Confirmed" and snap.diamondReward ~= nil then
			self.diamondSyncStartedAt = nil
			if self.diamondIcon then
				self.diamondIcon.Visible = true
			end
			if self.diamondRetryButton then
				self.diamondRetryButton.Visible = false
			end
			self.diamondRewardLabel.TextColor3 = Color3.fromRGB(165, 244, 255)
			SetFittedText(self.diamondRewardLabel, GameTexts.Settlement.SettlementDiamondEarned, { tostring(snap.diamondReward) })
		elseif syncState == "Failed" then
			self.diamondSyncStartedAt = nil
			if self.diamondIcon then
				self.diamondIcon.Visible = false
			end
			if self.diamondRetryButton then
				self.diamondRetryButton.Visible = snap.settlementRoundKey ~= nil
				SetButtonEnabled(self.diamondRetryButton, true)
			end
			if self.diamondRetryLabel then
				SetFittedText(self.diamondRetryLabel, GameTexts.Settlement.SettlementDiamondRetry)
			end
			self.diamondRewardLabel.TextColor3 = Color3.fromRGB(255, 198, 92)
			SetFittedText(self.diamondRewardLabel, GameTexts.Settlement.SettlementDiamondSyncFailed)
		else
			if self.diamondSyncStartedAt == nil then
				self.diamondSyncStartedAt = os.clock()
			end
			if self.diamondIcon then
				self.diamondIcon.Visible = true
			end
			local timedOut = (os.clock() - (self.diamondSyncStartedAt :: number)) >= Config.DiamondTuning.SettlementSyncTimeoutSeconds
			if self.diamondRetryButton then
				self.diamondRetryButton.Visible = timedOut and snap.settlementRoundKey ~= nil
				SetButtonEnabled(self.diamondRetryButton, true)
			end
			if self.diamondRetryLabel then
				SetFittedText(self.diamondRetryLabel, GameTexts.Settlement.SettlementDiamondRetry)
			end
			self.diamondRewardLabel.TextColor3 = Color3.fromRGB(215, 232, 255)
			SetFittedText(
				self.diamondRewardLabel,
				if timedOut then GameTexts.Settlement.SettlementDiamondSyncFailed else GameTexts.Settlement.SettlementDiamondSyncing
			)
		end
	end

	local agreedSet: { [number]: boolean } = {}
	for _, uid in snap.agreedUserIds do
		agreedSet[uid] = true
	end

	local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
	local teammateIds = SettlementRules.GetTeammatesForViewer(snap.memberUserIds, localUserId)
	local showTeammates = #teammateIds > 0
	self.teammatesCard.Visible = showTeammates
	self.panelFrame.Size = if showTeammates then UDim2.fromOffset(840, 836) else UDim2.fromOffset(840, 536)
	local barOffsetY = if showTeammates then -76 else -70
	self.buttonsRow.Position = UDim2.new(0.5, 0, 1, barOffsetY)
	self.resettingBar.Position = UDim2.new(0.5, 0, 1, barOffsetY)

	local isResetting = snap.stage == "Resetting"
	SyncTeammates(self, teammateIds, agreedSet, isResetting)
	RefreshRematchButtonText(self, snap, agreedSet)

	if isResetting then
		if self.resetStartedAt == nil then
			self.resetStartedAt = os.clock()
		end
		self.buttonsRow.Visible = false
		self.resettingBar.Visible = true
		SetFittedText(self.resettingText, GameTexts.Settlement.SettlementResetting)
		SetButtonEnabled(self.lobbyButton, false)
		SetButtonEnabled(self.rematchButton, false)
	else
		self.resetStartedAt = nil
		self.buttonsRow.Visible = true
		self.resettingBar.Visible = false
		SetButtonEnabled(self.lobbyButton, not self.lobbyPending)
		SetButtonEnabled(self.rematchButton, true)
	end

	if self.errorMessageId then
		self.errorText.Visible = true
		SetFittedText(self.errorText, GameTexts.Settlement[self.errorMessageId])
	else
		self.errorText.Visible = false
	end
end

function SettlementWindow.new(frame: Frame, windowId: string, uiActions: UIActions): SettlementWindow
	local self = setmetatable(WindowBase.new(frame, windowId, uiActions, WindowBase.OpenAnimation.Scale) :: any, SettlementWindow) :: SettlementWindow
	local panel = frame:WaitForChild("PanelFrame") :: Frame
	local statsCard = panel:WaitForChild("StatsCard") :: Frame
	local daysCol = statsCard:WaitForChild("DaysCol") :: Frame
	local timeCol = statsCard:WaitForChild("TimeCol") :: Frame
	local producedCol = statsCard:WaitForChild("ProducedCol") :: Frame
	local teammatesCard = panel:WaitForChild("TeammatesCard") :: Frame
	local teammatesHeader = teammatesCard:WaitForChild("TeammatesHeader") :: Frame
	local buttonsRow = panel:WaitForChild("ButtonsRow") :: Frame
	local lobbyBtn = buttonsRow:WaitForChild("LobbyButton") :: ImageButton
	local lobbyVis = lobbyBtn:WaitForChild("VisualFrame") :: Frame
	local rematchBtn = buttonsRow:WaitForChild("RematchButton") :: ImageButton
	local rematchVis = rematchBtn:FindFirstChild("VisualFrame")
	local resettingBar = panel:WaitForChild("ResettingBar") :: Frame

	self.panelFrame = panel
	self.skullIcon = panel:WaitForChild("SkullIcon") :: ImageLabel
	self.titleLabel = panel:WaitForChild("TitleText") :: TextLabel
	self.daysLabel = daysCol:WaitForChild("LabelText") :: TextLabel
	self.daysValue = daysCol:WaitForChild("ValueText") :: TextLabel
	self.timeLabel = timeCol:WaitForChild("LabelText") :: TextLabel
	self.timeValue = timeCol:WaitForChild("ValueText") :: TextLabel
	self.producedLabel = producedCol:WaitForChild("LabelText") :: TextLabel
	self.producedValue = producedCol:WaitForChild("ValueText") :: TextLabel
	self.teammatesCard = teammatesCard
	self.teammatesTitleLabel = teammatesHeader:WaitForChild("TeammatesTitleText") :: TextLabel
	self.teammatesRow = teammatesCard:WaitForChild("TeammatesRow") :: GuiObject
	self.teammateCardTemplate = teammatesCard:WaitForChild("TeammateCardTemplate") :: Frame
	local diamondBarNode = panel:FindFirstChild("DiamondRewardBar")
	self.diamondBar = if diamondBarNode and diamondBarNode:IsA("Frame") then diamondBarNode else nil
	if self.diamondBar then
		local dIcon = self.diamondBar:FindFirstChild("DiamondIcon", true)
		local dText = self.diamondBar:FindFirstChild("DiamondRewardText", true)
		local rBtn = self.diamondBar:FindFirstChild("RetryButton", true)
		local rText = if rBtn then rBtn:FindFirstChild("ButtonLabel", true) else nil
		self.diamondIcon = if dIcon and dIcon:IsA("ImageLabel") then dIcon else nil
		self.diamondRewardLabel = if dText and dText:IsA("TextLabel") then dText else nil
		self.diamondRetryButton = if rBtn and rBtn:IsA("ImageButton") then rBtn else nil
		self.diamondRetryLabel = if rText and rText:IsA("TextLabel") then rText else nil
	else
		self.diamondIcon = nil
		self.diamondRewardLabel = nil
		self.diamondRetryButton = nil
		self.diamondRetryLabel = nil
	end
	self.diamondSyncStartedAt = nil
	self.buttonsRow = buttonsRow
	self.lobbyButton = lobbyBtn
	self.lobbyLabel = lobbyVis:WaitForChild("ButtonLabel") :: TextLabel
	self.rematchButton = rematchBtn
	self.rematchVis = if rematchVis and rematchVis:IsA("Frame") then rematchVis else nil
	self.rematchMainText = (if rematchVis then rematchVis:WaitForChild("MainText") else rematchBtn:WaitForChild("MainText")) :: TextLabel
	self.rematchSubText = (if rematchVis then rematchVis:WaitForChild("SubText") else rematchBtn:WaitForChild("SubText")) :: TextLabel
	self.resettingBar = resettingBar
	self.resettingText = resettingBar:WaitForChild("ResettingText") :: TextLabel
	self.errorText = panel:WaitForChild("ErrorText") :: TextLabel
	self.cardsByUserId = {}
	self.cardOrder = {}
	self.snapshot = nil
	self.serverOffset = cachedServerOffset
	self.votePending = false
	self.votePendingAt = 0
	self.lobbyPending = false
	self.lobbyPendingAt = 0
	self.resetStartedAt = nil
	self.lastTimerDisplaySec = nil
	self.lastFriendPollAt = 0
	self.errorMessageId = nil
	self.destroyed = false
	return self
end

function SettlementWindow.OnInit(self: SettlementWindow): ()
	self.frame.Visible = true
	WindowBase.OnInit(self)
	activeWindow = self

	self.scope:Connect(self.lobbyButton.Activated:Connect(function(): ()
		if self.destroyed or self.lobbyPending then
			return
		end
		if self.snapshot and self.snapshot.stage == "Resetting" then
			return
		end
		self.lobbyPending = true
		self.lobbyPendingAt = os.clock()
		self.errorMessageId = nil
		self.errorText.Visible = false
		SetButtonEnabled(self.lobbyButton, false)
		NetMsg.FireRequestReturnToLobby()
	end))

	self.scope:Connect(self.rematchButton.Activated:Connect(function(): ()
		if self.destroyed or self.votePending or self.lobbyPending then
			return
		end
		local snap = self.snapshot
		if not snap or snap.stage == "Resetting" then
			return
		end
		local localUserId = if Players.LocalPlayer then Players.LocalPlayer.UserId else 0
		local currentlyAgreed = false
		for _, uid in snap.agreedUserIds do
			if uid == localUserId then
				currentlyAgreed = true
				break
			end
		end
		local nextAgree = if #snap.memberUserIds <= 1 then true else not currentlyAgreed
		self.votePending = true
		self.votePendingAt = os.clock()
		self.errorMessageId = nil
		self.errorText.Visible = false
		HorrorNet.FireRequest({
			action = "SettlementVote",
			agree = nextAgree,
		})
	end))

	if self.diamondRetryButton then
		self.scope:Connect(self.diamondRetryButton.Activated:Connect(function(): ()
			if self.destroyed then
				return
			end
			local snap = self.snapshot
			if not snap or not snap.settlementRoundKey then
				return
			end
			if snap.rewardSyncState == "Confirmed" then
				return
			end
			self.diamondSyncStartedAt = os.clock()
			local retryButton = self.diamondRetryButton :: ImageButton
			retryButton.Visible = false
			SetButtonEnabled(retryButton, false)
			if self.diamondRewardLabel then
				SetFittedText(self.diamondRewardLabel, GameTexts.Settlement.SettlementDiamondSyncing)
			end
			NetMsg.FireRequestRetrySettlementReward(snap.settlementRoundKey)
		end))
	end

	self.scope:Connect(RunService.Heartbeat:Connect(function(): ()
		if self.destroyed then
			return
		end
		local nowClock = os.clock()
		if nowClock - self.lastFriendPollAt >= 3.0 then
			self.lastFriendPollAt = nowClock
			for _, card in self.cardsByUserId do
				CheckTeammateFriendStatus(self, card)
			end
		end
		if self.votePending and nowClock - self.votePendingAt >= 2.0 then
			self.votePending = false
		end
		if self.lobbyPending and nowClock - self.lobbyPendingAt >= 6.0 then
			self.lobbyPending = false
			self.errorMessageId = "SettlementResetFailed"
			if self.snapshot then
				ApplySnapshot(self, self.snapshot)
			end
		end
		local snap = self.snapshot
		if not snap then
			return
		end
		if
			snap.rewardSyncState ~= "Confirmed"
			and self.diamondSyncStartedAt ~= nil
			and self.diamondRetryButton
			and not self.diamondRetryButton.Visible
			and (nowClock - self.diamondSyncStartedAt) >= Config.DiamondTuning.SettlementSyncTimeoutSeconds
		then
			ApplySnapshot(self, snap)
		end
		if snap.stage == "Resetting" then
			if self.resetStartedAt and nowClock - self.resetStartedAt >= Config.Horror.Settlement.ResetTimeoutSeconds then
				self.resetStartedAt = nil
				self.votePending = false
				self.lobbyPending = false
				self.errorMessageId = "SettlementResetFailed"
				local mutable = table.clone(snap)
				mutable.stage = "Waiting"
				ApplySnapshot(self, mutable)
			end
			return
		end
		if snap.countdownEndsAt ~= nil and #snap.memberUserIds > 1 then
			local now = workspace:GetServerTimeNow() + self.serverOffset
			local rem = math.max(0, math.ceil(snap.countdownEndsAt - now))
			if rem ~= self.lastTimerDisplaySec then
				local agreedSet: { [number]: boolean } = {}
				for _, uid in snap.agreedUserIds do
					agreedSet[uid] = true
				end
				RefreshRematchButtonText(self, snap, agreedSet)
			end
		end
	end))

	if cachedSnapshot then
		ApplySnapshot(self, cachedSnapshot)
	end
	task.defer(function(): ()
		if not self.destroyed and self.snapshot then
			SyncModalBackdrop(self, self.snapshot.outcome == "Victory")
		end
	end)
	task.delay(0.28, function(): ()
		if not self.destroyed and self.frame.Parent then
			TextFitting.FitMarkedRoot(self.frame)
		end
	end)
end

function SettlementWindow.OnClose(self: SettlementWindow): ()
	self.destroyed = true
	if activeWindow == self then
		activeWindow = nil
	end
	table.clear(self.cardsByUserId)
	table.clear(self.cardOrder)
	WindowBase.OnClose(self)
end

function SettlementWindow.PushSnapshot(snapshot: HorrorTypes.SettlementSnapshot, serverOffset: number): ()
	cachedSnapshot = snapshot
	cachedServerOffset = serverOffset
	if activeWindow and not activeWindow.destroyed then
		activeWindow.serverOffset = serverOffset
		activeWindow.errorMessageId = nil
		ApplySnapshot(activeWindow, snapshot)
	end
end

function SettlementWindow.ShowResetFailed(snapshot: HorrorTypes.SettlementSnapshot?, serverOffset: number): ()
	if snapshot then
		cachedSnapshot = snapshot
	end
	cachedServerOffset = serverOffset
	if activeWindow and not activeWindow.destroyed then
		activeWindow.serverOffset = serverOffset
		activeWindow.votePending = false
		activeWindow.lobbyPending = false
		activeWindow.resetStartedAt = nil
		activeWindow.errorMessageId = "SettlementResetFailed"
		if snapshot then
			ApplySnapshot(activeWindow, snapshot)
		elseif activeWindow.snapshot then
			ApplySnapshot(activeWindow, activeWindow.snapshot)
		end
	end
end

function SettlementWindow.ClearCachedSnapshot(): ()
	cachedSnapshot = nil
end

return SettlementWindow
