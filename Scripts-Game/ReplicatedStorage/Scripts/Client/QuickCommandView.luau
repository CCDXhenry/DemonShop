-- 公共快捷命令悬浮面板视图：克隆 QuickCommandFrame，提供分页分类、快捷指令/参数输入、执行反馈与中文实时监控
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local HorrorTypes = require(Shared.HorrorTypes)
local QuickCommandNet = require(Shared.QuickCommandNet)
local UIManager = require(script.Parent.UIManager)

local QuickCommandView = {}
QuickCommandView.__index = QuickCommandView

export type View = typeof(setmetatable({} :: {
	frame: Frame?,
	panel: Frame?,
	statusText: TextLabel?,
	feedbackText: TextLabel?,
	inputBox: TextBox?,
	tabs: { [string]: TextButton },
	pages: { [string]: Frame },
	toggleButtons: { [string]: TextButton },
	activeTab: string,
	conns: { RBXScriptConnection },
	playersSummary: { HorrorTypes.DebugMonitorEntry },
	soloNoWipe: boolean,
	showHitbox: boolean,
	healthLocked: boolean,
	lastFeedbackText: string?,
	lastFeedbackOk: boolean,
}, QuickCommandView))

local PHASE_LABELS: { [string]: string } = {
	Day = "白天",
	Night = "黑夜",
	DawnBlocked = "黎明阻塞",
	WipeResetting = "团灭重置中",
	Settling = "团队结算中",
}

local BLOCK_LABELS: { [string]: string } = {
	WallRitual = "墙面法阵",
	MonsterB = "怪物B",
	MutatingCorpse = "变异尸体",
	MonsterEgg = "尸蛋",
	MonsterC = "怪物C",
}

local ZONE_LABELS: { [string]: string } = {
	BasementSafe = "地下室安全区",
	Stair = "楼梯",
	FirstFloorDoor = "一楼门厅",
	FirstFloor = "一楼危险区",
}

local COLOR_TAB_ACTIVE_BG = Color3.fromRGB(115, 62, 175)
local COLOR_TAB_ACTIVE_STROKE = Color3.fromRGB(225, 170, 255)
local COLOR_TAB_IDLE_BG = Color3.fromRGB(36, 30, 52)
local COLOR_TAB_IDLE_STROKE = Color3.fromRGB(130, 110, 165)

local COLOR_TOGGLE_ON_BG = Color3.fromRGB(38, 100, 84)
local COLOR_TOGGLE_ON_STROKE = Color3.fromRGB(108, 235, 168)
local COLOR_TOGGLE_OFF_BG = Color3.fromRGB(48, 38, 72)
local COLOR_TOGGLE_OFF_STROKE = Color3.fromRGB(165, 125, 235)

local COLOR_FEEDBACK_OK = Color3.fromRGB(158, 245, 180)
local COLOR_FEEDBACK_ERR = Color3.fromRGB(255, 140, 158)

local function FitButtonLabel(btn: TextButton): ()
	local lbl = btn:FindFirstChild("Label")
	if lbl and lbl:IsA("TextLabel") then
		UIManager.FitTextLabel(lbl)
	end
end

local function SetButtonVisualState(btn: TextButton, labelText: string, bg: Color3, strokeColor: Color3): ()
	btn.BackgroundColor3 = bg
	local stroke = btn:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = strokeColor
	end
	local lbl = btn:FindFirstChild("Label")
	if lbl and lbl:IsA("TextLabel") then
		lbl.Text = labelText
		UIManager.FitTextLabel(lbl)
	end
end

local function SplitArgs(raw: unknown): { string }
	local out: { string } = {}
	if typeof(raw) ~= "string" then
		return out
	end
	for token in string.gmatch(raw, "%S+") do
		table.insert(out, token)
	end
	return out
end

local function ApplyTabSelection(self: View, tabKey: string): ()
	self.activeTab = tabKey
	for key, page in self.pages do
		page.Visible = key == tabKey
	end
	for key, tabBtn in self.tabs do
		local active = key == tabKey
		tabBtn.BackgroundColor3 = if active then COLOR_TAB_ACTIVE_BG else COLOR_TAB_IDLE_BG
		local stroke = tabBtn:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if active then COLOR_TAB_ACTIVE_STROKE else COLOR_TAB_IDLE_STROKE
		end
	end
end

local function RefreshToggleButtons(self: View): ()
	local soloBtn = self.toggleButtons.SoloNoWipe
	if soloBtn then
		SetButtonVisualState(
			soloBtn,
			"单人免团灭：" .. (if self.soloNoWipe then "开" else "关"),
			if self.soloNoWipe then COLOR_TOGGLE_ON_BG else COLOR_TOGGLE_OFF_BG,
			if self.soloNoWipe then COLOR_TOGGLE_ON_STROKE else COLOR_TOGGLE_OFF_STROKE
		)
	end
	local hitboxBtn = self.toggleButtons.Hitbox
	if hitboxBtn then
		SetButtonVisualState(
			hitboxBtn,
			"怪物碰撞盒：" .. (if self.showHitbox then "开" else "关"),
			if self.showHitbox then COLOR_TOGGLE_ON_BG else COLOR_TOGGLE_OFF_BG,
			if self.showHitbox then COLOR_TOGGLE_ON_STROKE else COLOR_TOGGLE_OFF_STROKE
		)
	end
	local healthLockBtn = self.toggleButtons.HealthLock
	if healthLockBtn then
		SetButtonVisualState(
			healthLockBtn,
			if self.healthLocked then "锁血：开" else "锁血：关",
			if self.healthLocked then COLOR_TOGGLE_ON_BG else COLOR_TOGGLE_OFF_BG,
			if self.healthLocked then COLOR_TOGGLE_ON_STROKE else COLOR_TOGGLE_OFF_STROKE
		)
	end
end

local function SubmitCommandInput(self: View): ()
	local box = self.inputBox
	if not box then
		return
	end
	local trimmed = string.match(box.Text, "^%s*(.-)%s*$") or ""
	if trimmed == "" then
		self:ShowFeedback("请输入命令，如 /AddCoins 5000 或 hp a 50", false)
		return
	end
	QuickCommandNet.FireRequest({
		rawText = trimmed,
	})
end

function QuickCommandView.new(): View
	return setmetatable({
		frame = nil,
		panel = nil,
		statusText = nil,
		feedbackText = nil,
		inputBox = nil,
		tabs = {},
		pages = {},
		toggleButtons = {},
		activeTab = "General",
		conns = {},
		playersSummary = {},
		soloNoWipe = false,
		showHitbox = false,
		healthLocked = false,
		lastFeedbackText = nil,
		lastFeedbackOk = true,
	}, QuickCommandView)
end

function QuickCommandView.SetEnabled(self: View, gui: ScreenGui, enabled: boolean): ()
	if not enabled then
		self:Destroy()
		return
	end
	if self.frame and self.frame.Parent then
		return
	end
	local center = gui:FindFirstChild("CenterFrame")
	local uiRoot = ReplicatedStorage:FindFirstChild("UI")
	local tpl = if uiRoot then uiRoot:FindFirstChild("QuickCommandFrame") else nil
	if not center or not tpl or not tpl:IsA("Frame") then
		return
	end
	local clone = tpl:Clone()
	clone.Name = "QuickCommandFrameActive"
	clone.Parent = center
	self.frame = clone

	local toggle = clone:FindFirstChild("ToggleButton")
	local panel = clone:FindFirstChild("PanelFrame")
	self.panel = if panel and panel:IsA("Frame") then panel else nil

	if toggle and toggle:IsA("TextButton") then
		FitButtonLabel(toggle)
		if self.panel then
			table.insert(self.conns, toggle.Activated:Connect(function(): ()
				if self.panel then
					self.panel.Visible = not self.panel.Visible
				end
			end))
		end
	end

	if not self.panel then
		return
	end

	local header = self.panel:FindFirstChild("HeaderBar")
	if header then
		local title = header:FindFirstChild("TitleText")
		if title and title:IsA("TextLabel") then
			UIManager.FitTextLabel(title)
		end
		local closeBtn = header:FindFirstChild("CloseButton")
		if closeBtn and closeBtn:IsA("TextButton") then
			FitButtonLabel(closeBtn)
			table.insert(self.conns, closeBtn.Activated:Connect(function(): ()
				if self.panel then
					self.panel.Visible = false
				end
			end))
		end
	end

	local tabsBar = self.panel:FindFirstChild("TabsBar")
	if tabsBar then
		for _, child in tabsBar:GetChildren() do
			if child:IsA("TextButton") then
				FitButtonLabel(child)
				local tabKey = child:GetAttribute("TabKey")
				if typeof(tabKey) == "string" then
					self.tabs[tabKey] = child
					table.insert(self.conns, child.Activated:Connect(function(): ()
						ApplyTabSelection(self, tabKey)
					end))
				end
			end
		end
	end

	local pagesContainer = self.panel:FindFirstChild("PagesContainer")
	if pagesContainer then
		for _, page in pagesContainer:GetChildren() do
			if page:IsA("Frame") then
				local pageKey = page:GetAttribute("PageKey")
				if typeof(pageKey) == "string" then
					self.pages[pageKey] = page
				end
				for _, btn in page:GetChildren() do
					if btn:IsA("TextButton") then
						FitButtonLabel(btn)
						local toggleKey = btn:GetAttribute("ToggleKey")
						if typeof(toggleKey) == "string" then
							self.toggleButtons[toggleKey] = btn
						end
						local localAction = btn:GetAttribute("LocalAction")
						if localAction == "PreviewOpening" or localAction == "PreviewFinale" then
							table.insert(self.conns, btn.Activated:Connect(function(): ()
								local event = gui:FindFirstChild(localAction)
								if event and event:IsA("BindableEvent") then
									if self.panel then
										self.panel.Visible = false
									end
									event:Fire()
								end
							end))
						else
							local cmd = btn:GetAttribute("CommandName")
							if typeof(cmd) == "string" then
								local args = SplitArgs(btn:GetAttribute("CommandArgs"))
								table.insert(self.conns, btn.Activated:Connect(function(): ()
									QuickCommandNet.FireRequest({
										command = cmd,
										args = if toggleKey == "HealthLock"
											then { if self.healthLocked then "off" else "on" }
											else args,
									})
								end))
							end
						end
					end
				end
			end
		end
	end

	local inputBar = self.panel:FindFirstChild("CommandInputBar")
	if inputBar then
		local box = inputBar:FindFirstChild("CommandTextBox")
		if box and box:IsA("TextBox") then
			self.inputBox = box
			table.insert(self.conns, box.FocusLost:Connect(function(enterPressed: boolean): ()
				if enterPressed then
					SubmitCommandInput(self)
				end
			end))
		end
		local execBtn = inputBar:FindFirstChild("ExecuteButton")
		if execBtn and execBtn:IsA("TextButton") then
			FitButtonLabel(execBtn)
			table.insert(self.conns, execBtn.Activated:Connect(function(): ()
				SubmitCommandInput(self)
			end))
		end
	end

	local feedbackBar = self.panel:FindFirstChild("FeedbackBar")
	local fbLbl = if feedbackBar then feedbackBar:FindFirstChild("FeedbackText") else nil
	if fbLbl and fbLbl:IsA("TextLabel") then
		self.feedbackText = fbLbl
		if self.lastFeedbackText then
			fbLbl.Text = self.lastFeedbackText
			fbLbl.TextColor3 = if self.lastFeedbackOk then COLOR_FEEDBACK_OK else COLOR_FEEDBACK_ERR
		end
		UIManager.FitTextLabel(fbLbl)
	end

	local statusBox = self.panel:FindFirstChild("StatusBox")
	local st = if statusBox then statusBox:FindFirstChild("StatusText") else nil
	self.statusText = if st and st:IsA("TextLabel") then st else nil

	ApplyTabSelection(self, self.activeTab)
	RefreshToggleButtons(self)
end

function QuickCommandView.ShowFeedback(self: View, message: string, ok: boolean): ()
	self.lastFeedbackText = message
	self.lastFeedbackOk = ok
	if self.feedbackText then
		self.feedbackText.Text = message
		self.feedbackText.TextColor3 = if ok then COLOR_FEEDBACK_OK else COLOR_FEEDBACK_ERR
		UIManager.FitTextLabel(self.feedbackText)
	end
end

function QuickCommandView.SetHealthLocked(self: View, enabled: boolean): ()
	if self.healthLocked ~= enabled then
		self.healthLocked = enabled
		RefreshToggleButtons(self)
	end
end

function QuickCommandView.SetToggleStates(self: View, soloNoWipe: boolean?, showHitbox: boolean?): ()
	local changed = false
	if soloNoWipe ~= nil and self.soloNoWipe ~= soloNoWipe then
		self.soloNoWipe = soloNoWipe
		changed = true
	end
	if showHitbox ~= nil and self.showHitbox ~= showHitbox then
		self.showHitbox = showHitbox
		changed = true
	end
	if changed and self.frame then
		RefreshToggleButtons(self)
	end
end

function QuickCommandView.UpdateHorrorMonitor(self: View, entries: { HorrorTypes.DebugMonitorEntry }?, soloNoWipe: boolean?): ()
	if entries then
		self.playersSummary = entries
	end
	if soloNoWipe ~= nil then
		self:SetToggleStates(soloNoWipe, nil)
	end
end

function QuickCommandView.RefreshHorrorStatus(
	self: View,
	dayIndex: number,
	phase: HorrorTypes.PhaseKind,
	remaining: number,
	blocked: { HorrorTypes.BlockReason },
	monstersCount: number
): ()
	if not self.statusText or not self.panel or not self.panel.Visible then
		return
	end
	local blockedNames: { string } = {}
	for _, reason in blocked do
		table.insert(blockedNames, BLOCK_LABELS[reason] or reason)
	end
	local lines: { string } = {
		string.format(
			"第 %d 天 | %s | 剩余 %.1f 秒 | 免团灭：%s | 碰撞盒：%s",
			dayIndex,
			PHASE_LABELS[phase] or phase,
			remaining,
			if self.soloNoWipe then "开" else "关",
			if self.showHitbox then "开" else "关"
		),
		"阻塞原因：" .. (if #blockedNames > 0 then table.concat(blockedNames, "、") else "无") .. " | 存活目标：" .. tostring(monstersCount),
	}
	for _, p in self.playersSummary do
		table.insert(lines, string.format(
			"%s：%s | 危险 %.1fs 躲藏 %.1fs%s",
			p.name,
			ZONE_LABELS[p.zone] or p.zone,
			p.danger,
			p.safeHide,
			if p.dead then " [已阵亡]" else ""
		))
	end
	self.statusText.Text = table.concat(lines, "\n")
end

function QuickCommandView.Destroy(self: View): ()
	for _, c in self.conns do
		c:Disconnect()
	end
	table.clear(self.conns)
	table.clear(self.tabs)
	table.clear(self.pages)
	table.clear(self.toggleButtons)
	if self.frame then
		self.frame:Destroy()
		self.frame = nil
	end
	self.panel = nil
	self.statusText = nil
	self.feedbackText = nil
	self.inputBox = nil
end

return QuickCommandView
