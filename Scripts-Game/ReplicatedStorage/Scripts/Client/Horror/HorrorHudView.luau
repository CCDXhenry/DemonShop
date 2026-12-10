-- 恐怖事件主 HUD 视图：管理右上昼夜倒计时胶囊、黎明阻塞提示、事件横幅（自动避让画符条）、全屏浓雾渐晕、全屏复活与团灭遮罩
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Sound = require(Shared.GameSoundTool)
local HorrorRules = require(Shared.HorrorRules)
local HorrorTypes = require(Shared.HorrorTypes)
local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local ProcessingText = require(script.Parent.Parent.ProcessingTextTool)

local HorrorHudView = {}
HorrorHudView.__index = HorrorHudView

export type View = typeof(setmetatable({} :: {
	gui: ScreenGui,
	texts: ProcessingText.Controller,
	paintFrame: GuiObject?,
	topFrame: ImageLabel?,
	phaseIcon: ImageLabel?,
	dayPhaseText: TextLabel?,
	blockedBannerFrame: GuiObject?,
	blockedBannerText: TextLabel?,
	fogDangerFrame: GuiObject?,
	dangerBarFill: Frame?,
	dangerStatusText: TextLabel?,
	alertBanner: ImageLabel?,
	alertText: TextLabel?,
	fogBackdrop: ImageLabel?,
	respawnBackdrop: GuiObject?,
	respawnOverlay: Frame?,
	respawnTitleText: TextLabel?,
	respawnTimerText: TextLabel?,
	wipeBackdrop: GuiObject?,
	wipeOverlay: Frame?,
	wipeTitleText: TextLabel?,
	wipeSubText: TextLabel?,
	talismanModal: Frame?,
	talismanStockText: TextLabel?,
	talismanCountdownText: TextLabel?,
	talismanConfirmBtn: ImageButton?,
	talismanDeclineBtn: ImageButton?,
	talismanConns: { RBXScriptConnection },
	alertEndsAt: number,
	lastBannerPaintState: boolean?,
	pulsePhase: number,
}, HorrorHudView))

local function BlockReasonSource(reason: string): string?
	if reason == "WallRitual" then
		return GameTexts.Horror.HorrorBlockWallRitual.source
	elseif reason == "MonsterB" then
		return GameTexts.Horror.HorrorBlockMonsterB.source
	elseif reason == "MutatingCorpse" then
		return GameTexts.Horror.HorrorBlockMutatingCorpse.source
	elseif reason == "MonsterEgg" then
		return GameTexts.Horror.HorrorBlockMonsterEgg.source
	elseif reason == "MonsterC" then
		return GameTexts.Horror.HorrorBlockMonsterC.source
	end
	return nil
end

local function FormatTime(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	local m = math.floor(s / 60)
	local rem = s % 60
	return string.format("%02d:%02d", m, rem)
end

local function FindDescendantOfType(root: Instance?, name: string, className: string): Instance?
	if not root then
		return nil
	end
	local node = root:FindFirstChild(name, true)
	if node and node:IsA(className) then
		return node
	end
	return nil
end

local function SyncAlertBannerPosition(self: View): ()
	local banner = self.alertBanner
	if not banner then
		return
	end
	local painting = self.paintFrame ~= nil and self.paintFrame.Visible
	if self.lastBannerPaintState == painting then
		return
	end
	self.lastBannerPaintState = painting
	local defaultY = banner:GetAttribute("DefaultY")
	local avoidY = banner:GetAttribute("PaintAvoidY")
	local y = if painting
		then (if typeof(avoidY) == "number" then avoidY else 118)
		else (if typeof(defaultY) == "number" then defaultY else 28)
	banner.Position = UDim2.fromOffset(960, y)
end

function HorrorHudView.new(gui: ScreenGui): View
	local texts = ProcessingText.new()
	local center = gui:FindFirstChild("CenterFrame")
	local horrorCanvas = gui:FindFirstChild("HorrorOverlayCanvas")

	local paintFrame = if center then center:FindFirstChild("PaintFrame") else nil
	local topFrame = if center then center:FindFirstChild("DayNightTopFrame") else nil
	local phaseIcon = if topFrame then topFrame:FindFirstChild("PhaseIcon") else nil
	local dayPhaseText = FindDescendantOfType(topFrame, "DayPhaseText", "TextLabel") :: TextLabel?
	local blockedBannerFrame = if topFrame then topFrame:FindFirstChild("BlockedBannerFrame") else nil
	local blockedBannerText = FindDescendantOfType(topFrame, "BlockedBannerText", "TextLabel") :: TextLabel?
	local fogDangerFrame = if topFrame then topFrame:FindFirstChild("FogDangerFrame") else nil
	local dangerBarFill = FindDescendantOfType(fogDangerFrame, "DangerBarFill", "Frame") :: Frame?
	local dangerStatusText = FindDescendantOfType(fogDangerFrame, "DangerStatusText", "TextLabel") :: TextLabel?
	local alertBanner = if center then center:FindFirstChild("HorrorAlertBanner") else nil
	local alertText = FindDescendantOfType(alertBanner, "AlertText", "TextLabel") :: TextLabel?

	local fogBackdrop = gui:FindFirstChild("FogVignetteBackdrop")
	local respawnBackdrop = gui:FindFirstChild("RespawnBackdrop")
	local wipeBackdrop = gui:FindFirstChild("WipeResetBackdrop")

	local respawnOverlay = if horrorCanvas then horrorCanvas:FindFirstChild("RespawnOverlayFrame") else nil
	local respawnTitleText = FindDescendantOfType(respawnOverlay, "RespawnTitleText", "TextLabel") :: TextLabel?
	local respawnTimerText = FindDescendantOfType(respawnOverlay, "RespawnTimerText", "TextLabel") :: TextLabel?

	local wipeOverlay = if horrorCanvas then horrorCanvas:FindFirstChild("WipeResetOverlayFrame") else nil
	local wipeTitleText = FindDescendantOfType(wipeOverlay, "WipeTitleText", "TextLabel") :: TextLabel?
	local wipeSubText = FindDescendantOfType(wipeOverlay, "WipeSubText", "TextLabel") :: TextLabel?

	local talismanModal = if horrorCanvas then horrorCanvas:FindFirstChild("ReviveTalismanModal") else nil
	local talismanCard = if talismanModal then talismanModal:FindFirstChild("ModalCard") else nil
	local talismanStockText = FindDescendantOfType(talismanCard, "StockText", "TextLabel") :: TextLabel?
	local talismanCountdownText = FindDescendantOfType(talismanCard, "CountdownText", "TextLabel") :: TextLabel?
	local talismanConfirmBtn = if talismanCard then talismanCard:FindFirstChild("ConfirmButton") else nil
	local talismanDeclineBtn = if talismanCard then talismanCard:FindFirstChild("DeclineButton") else nil

	if respawnTitleText then
		texts:Bind(respawnTitleText, { textId = "HorrorRespawnTitle" })
	end
	if wipeTitleText then
		texts:Bind(wipeTitleText, { textId = "HorrorWipeBanner" })
	end
	if wipeSubText then
		texts:Bind(wipeSubText, { textId = "HorrorWipeResetting" })
	end

	return setmetatable({
		gui = gui,
		texts = texts,
		paintFrame = if paintFrame and paintFrame:IsA("GuiObject") then paintFrame else nil,
		topFrame = if topFrame and topFrame:IsA("ImageLabel") then topFrame else nil,
		phaseIcon = if phaseIcon and phaseIcon:IsA("ImageLabel") then phaseIcon else nil,
		dayPhaseText = dayPhaseText,
		blockedBannerFrame = if blockedBannerFrame and blockedBannerFrame:IsA("GuiObject") then blockedBannerFrame else nil,
		blockedBannerText = blockedBannerText,
		fogDangerFrame = if fogDangerFrame and fogDangerFrame:IsA("GuiObject") then fogDangerFrame else nil,
		dangerBarFill = dangerBarFill,
		dangerStatusText = dangerStatusText,
		alertBanner = if alertBanner and alertBanner:IsA("ImageLabel") then alertBanner else nil,
		alertText = alertText,
		fogBackdrop = if fogBackdrop and fogBackdrop:IsA("ImageLabel") then fogBackdrop else nil,
		respawnBackdrop = if respawnBackdrop and respawnBackdrop:IsA("GuiObject") then respawnBackdrop else nil,
		respawnOverlay = if respawnOverlay and respawnOverlay:IsA("Frame") then respawnOverlay else nil,
		respawnTitleText = respawnTitleText,
		respawnTimerText = respawnTimerText,
		wipeBackdrop = if wipeBackdrop and wipeBackdrop:IsA("GuiObject") then wipeBackdrop else nil,
		wipeOverlay = if wipeOverlay and wipeOverlay:IsA("Frame") then wipeOverlay else nil,
		wipeTitleText = wipeTitleText,
		wipeSubText = wipeSubText,
		talismanModal = if talismanModal and talismanModal:IsA("Frame") then talismanModal else nil,
		talismanStockText = talismanStockText,
		talismanCountdownText = talismanCountdownText,
		talismanConfirmBtn = if talismanConfirmBtn and talismanConfirmBtn:IsA("ImageButton") then talismanConfirmBtn else nil,
		talismanDeclineBtn = if talismanDeclineBtn and talismanDeclineBtn:IsA("ImageButton") then talismanDeclineBtn else nil,
		talismanConns = {},
		alertEndsAt = 0,
		lastBannerPaintState = nil,
		pulsePhase = 0,
	}, HorrorHudView)
end

function HorrorHudView.ShowAlert(self: View, textId: GameTexts.TextId, color: Color3, duration: number, soundName: string?, arg1: string?): ()
	if self.alertBanner and self.alertText then
		SyncAlertBannerPosition(self)
		self.texts:Bind(self.alertText, {
			textId = textId,
			args = if arg1 ~= nil then { arg1 } else nil,
		})
		self.alertBanner.ImageColor3 = Color3.new(1, 1, 1):Lerp(color, 0.35)
		self.alertBanner.Visible = true
		self.alertEndsAt = os.clock() + duration
	end
	if soundName and soundName ~= "" then
		Sound.Play(soundName, nil, nil, false)
	end
end

function HorrorHudView.SetWipeOverlay(self: View, visible: boolean): ()
	if self.wipeBackdrop then
		self.wipeBackdrop.Visible = visible
	end
	if self.wipeOverlay then
		self.wipeOverlay.Visible = visible
		if visible then
			if self.wipeTitleText then
				self.texts:Bind(self.wipeTitleText, { textId = "HorrorWipeBanner" })
			end
			if self.wipeSubText then
				self.texts:Bind(self.wipeSubText, { textId = "HorrorWipeResetting" })
			end
		end
	end
end

function HorrorHudView.SetTalismanCallbacks(self: View, onConfirm: () -> (), onDecline: () -> ()): ()
	for _, conn in self.talismanConns do
		conn:Disconnect()
	end
	table.clear(self.talismanConns)
	if self.talismanConfirmBtn then
		table.insert(self.talismanConns, self.talismanConfirmBtn.Activated:Connect(onConfirm))
	end
	if self.talismanDeclineBtn then
		table.insert(self.talismanConns, self.talismanDeclineBtn.Activated:Connect(onDecline))
	end
end

function HorrorHudView.UpdateTalismanModal(self: View, pendingEndsAt: number?, stock: number, now: number, phase: HorrorTypes.PhaseKind): boolean
	local show = pendingEndsAt ~= nil and now < pendingEndsAt and phase ~= "WipeResetting"
	if self.talismanModal then
		self.talismanModal.Visible = show
		if show and pendingEndsAt then
			local left = math.max(1, math.ceil(pendingEndsAt - now))
			if self.talismanCountdownText then
				self.talismanCountdownText.Text = string.format("%ds", left)
			end
			if self.talismanStockText then
				self.texts:Bind(self.talismanStockText, { textId = "PermShopTalismanStock", args = { tostring(stock) } })
			end
		end
	end
	return show
end

function HorrorHudView.ClearTransientAlerts(self: View): ()
	self.alertEndsAt = 0
	if self.alertBanner then
		self.alertBanner.Visible = false
	end
	if self.blockedBannerFrame then
		self.blockedBannerFrame.Visible = false
	end
	if self.fogDangerFrame then
		self.fogDangerFrame.Visible = false
	end
	if self.dangerBarFill then
		self.dangerBarFill.Size = UDim2.fromScale(0, 1)
	end
	if self.fogBackdrop then
		self.fogBackdrop.Visible = false
	end
	if self.respawnBackdrop then
		self.respawnBackdrop.Visible = false
	end
	if self.respawnOverlay then
		self.respawnOverlay.Visible = false
	end
	if self.talismanModal then
		self.talismanModal.Visible = false
	end
end

function HorrorHudView.Update(
	self: View,
	dt: number,
	now: number,
	dayIndex: number,
	phase: HorrorTypes.PhaseKind,
	phaseEndsAt: number,
	blockedReasons: { HorrorTypes.BlockReason },
	fogState: HorrorTypes.FogPlayerState,
	fogActive: boolean,
	respawnEndsAt: number?,
	suppressRespawnOverlay: boolean?,
	ritualPressure: number?
): ()
	self.pulsePhase += dt * 4.5
	local remaining = math.max(0, phaseEndsAt - now)

	if self.dayPhaseText then
		if phase == "Day" then
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorDayLabel", args = { tostring(dayIndex), FormatTime(remaining) } })
		elseif phase == "Night" then
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorNightLabel", args = { tostring(dayIndex), FormatTime(remaining) } })
		elseif phase == "DawnBlocked" then
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorDawnBlocked", args = { tostring(dayIndex) } })
		else
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorWipeBanner" })
		end
	end

	if self.phaseIcon and self.topFrame then
		local attrName = if phase == "Day"
			then "DayIcon"
			elseif phase == "Night" then "NightIcon"
			else "BlockedIcon"
		local iconAsset = self.topFrame:GetAttribute(attrName)
		if typeof(iconAsset) == "string" and iconAsset ~= "" and self.phaseIcon.Image ~= iconAsset then
			self.phaseIcon.Image = iconAsset
		end
	end

	local showBlocked = phase == "DawnBlocked" and #blockedReasons > 0
	if self.blockedBannerFrame then
		self.blockedBannerFrame.Visible = showBlocked
	end
	if self.blockedBannerText and showBlocked then
		local translated: { string } = {}
		for _, reason in blockedReasons do
			local source = BlockReasonSource(tostring(reason))
			if source then
				table.insert(translated, TranslationTool.Translate(self.blockedBannerText, source))
			else
				table.insert(translated, tostring(reason))
			end
		end
		self.texts:Bind(self.blockedBannerText, {
			textId = "HorrorBlockedPrefix",
			args = { table.concat(translated, " / ") },
		})
		self.blockedBannerText.TextTransparency = 0.05 + 0.25 * (0.5 + 0.5 * math.sin(self.pulsePhase * 1.4))
	end

	if self.fogDangerFrame then
		self.fogDangerFrame.Visible = fogActive
		if fogActive then
			self.fogDangerFrame.Position = if showBlocked then UDim2.fromOffset(330, 120) else UDim2.fromOffset(330, 74)
			local isResetting = fogState.safeHideSeconds > 0 and fogState.dangerSeconds > 0
			if isResetting then
				local resetWindow = math.max(1, Config.Horror.FogHunt.BasementResetSeconds)
				local resetRatio = math.clamp(1 - fogState.safeHideSeconds / resetWindow, 0, 1)
				local remSec = math.max(1, math.ceil(resetWindow - fogState.safeHideSeconds))
				if self.dangerBarFill then
					self.dangerBarFill.Size = UDim2.fromScale(resetRatio, 1)
					self.dangerBarFill.BackgroundColor3 = Color3.fromRGB(70, 225, 165)
				end
				if self.dangerStatusText then
					self.texts:Bind(self.dangerStatusText, { textId = "HorrorFogDangerResetting", args = { tostring(remSec) } })
				end
			else
				local ratio = HorrorRules.ComputeFogDangerRatio(fogState.dangerSeconds, Config.Horror.FogHunt.ChaseSeconds)
				local pct = math.clamp(math.round(ratio * 100), 0, 100)
				local fillColor = Color3.fromRGB(80, 165, 255)
				local textId: GameTexts.TextId = "HorrorFogDangerSafe"
				if fogState.stage == "Chase" then
					local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase * 2.2)
					fillColor = Color3.fromRGB(235, 35, 65):Lerp(Color3.fromRGB(255, 95, 115), pulse)
					textId = "HorrorFogDangerChase"
				elseif fogState.stage == "Approach" then
					fillColor = Color3.fromRGB(255, 110, 65)
					textId = "HorrorFogDangerApproach"
				elseif fogState.stage == "Warn" then
					fillColor = Color3.fromRGB(255, 195, 70)
					textId = "HorrorFogDangerWarn"
				end
				if self.dangerBarFill then
					self.dangerBarFill.Size = UDim2.fromScale(ratio, 1)
					self.dangerBarFill.BackgroundColor3 = fillColor
				end
				if self.dangerStatusText then
					self.texts:Bind(self.dangerStatusText, { textId = textId, args = { tostring(pct) } })
				end
			end
		end
	end

	if self.alertBanner and self.alertBanner.Visible then
		SyncAlertBannerPosition(self)
		if os.clock() >= self.alertEndsAt then
			self.alertBanner.Visible = false
		end
	end

	if self.fogBackdrop then
		local ritualAlpha = if ritualPressure ~= nil then math.clamp(ritualPressure, 0, 1) else 0
		if fogActive and fogState.dangerSeconds > 0 then
			self.fogBackdrop.Visible = true
			local ratio = HorrorRules.ComputeFogDangerRatio(fogState.dangerSeconds, Config.Horror.FogHunt.ChaseSeconds)
			local baseAlpha = 0.85 - ratio * 0.69
			if fogState.stage == "Chase" then
				self.fogBackdrop.ImageColor3 = Color3.fromRGB(165, 22, 42)
				self.fogBackdrop.ImageTransparency = math.clamp(baseAlpha + 0.11 * math.sin(self.pulsePhase * 2.2), 0.12, 0.92)
			elseif fogState.stage == "Approach" then
				self.fogBackdrop.ImageColor3 = Color3.fromRGB(115, 34, 62)
				self.fogBackdrop.ImageTransparency = math.clamp(baseAlpha + 0.08 * math.sin(self.pulsePhase), 0.18, 0.92)
			elseif fogState.stage == "Warn" then
				self.fogBackdrop.ImageColor3 = Color3.fromRGB(64, 48, 92)
				self.fogBackdrop.ImageTransparency = math.clamp(baseAlpha + 0.04 * math.sin(self.pulsePhase * 0.8), 0.3, 0.92)
			else
				self.fogBackdrop.ImageColor3 = Color3.fromRGB(32, 46, 86)
				self.fogBackdrop.ImageTransparency = math.clamp(baseAlpha, 0.45, 0.92)
			end
		elseif ritualAlpha > 0.15 then
			local intensity = (ritualAlpha - 0.15) / 0.85
			local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase * (1.1 + ritualAlpha * 1.3))
			self.fogBackdrop.Visible = true
			self.fogBackdrop.ImageColor3 = Color3.fromRGB(165, 16, 28)
			self.fogBackdrop.ImageTransparency = math.clamp(0.90 - intensity * 0.50 - 0.10 * pulse * intensity, 0.26, 0.94)
		else
			self.fogBackdrop.Visible = false
		end
	end

	local showRespawn = respawnEndsAt ~= nil and phase ~= "WipeResetting" and suppressRespawnOverlay ~= true
	if self.respawnBackdrop then
		self.respawnBackdrop.Visible = showRespawn
	end
	if self.respawnOverlay then
		self.respawnOverlay.Visible = showRespawn
		if showRespawn and respawnEndsAt then
			local left = math.max(0, math.ceil(respawnEndsAt - now))
			if self.respawnTitleText then
				self.texts:Bind(self.respawnTitleText, { textId = "HorrorRespawnTitle" })
			end
			if self.respawnTimerText then
				self.texts:Bind(self.respawnTimerText, { textId = "HorrorRespawnCountdown", args = { tostring(left) } })
			end
		end
	end
end

function HorrorHudView.Destroy(self: View): ()
	if self.alertBanner then
		self.alertBanner.Visible = false
	end
	if self.blockedBannerFrame then
		self.blockedBannerFrame.Visible = false
	end
	if self.fogDangerFrame then
		self.fogDangerFrame.Visible = false
	end
	if self.fogBackdrop then
		self.fogBackdrop.Visible = false
	end
	if self.respawnBackdrop then
		self.respawnBackdrop.Visible = false
	end
	if self.respawnOverlay then
		self.respawnOverlay.Visible = false
	end
	if self.wipeBackdrop then
		self.wipeBackdrop.Visible = false
	end
	if self.wipeOverlay then
		self.wipeOverlay.Visible = false
	end
	if self.talismanModal then
		self.talismanModal.Visible = false
	end
	for _, conn in self.talismanConns do
		conn:Disconnect()
	end
	table.clear(self.talismanConns)
	self.texts:Destroy()
end

return HorrorHudView
