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
local TextFitting = require(script.Parent.Parent.UIManager.TextFitting)

local HorrorHudView = {}
HorrorHudView.__index = HorrorHudView

type DawnDiamondSlot = {
	image: ImageLabel,
	scale: UIScale?,
}

type DawnDecorLine = {
	frame: Frame,
	baseAlpha: number,
}

type DawnDecorStroke = {
	stroke: UIStroke,
	baseAlpha: number,
}

type CityPopDiamondSlot = {
	image: ImageLabel,
	scale: UIScale?,
	pulse: number,
}

type PersistentEventSlot = {
	row: Frame,
	cardFrame: Frame?,
	cardScale: UIScale?,
	stroke: UIStroke?,
	barFill: Frame?,
	flashOverlay: Frame?,
	sweepOverlay: Frame?,
	icon: ImageLabel?,
	alertText: TextLabel?,
	valueText: TextLabel?,
	lastTextId: GameTexts.TextId?,
	lastValueText: string?,
	lastHasValue: boolean?,
}

export type View = typeof(setmetatable({} :: {
	gui: ScreenGui,
	texts: ProcessingText.Controller,
	paintFrame: GuiObject?,
	wallRitualPercentText: GuiObject?,
	topFrame: ImageLabel?,
	phaseIcon: ImageLabel?,
	dayPhaseText: TextLabel?,
	blockedBannerFrame: GuiObject?,
	blockedBannerText: TextLabel?,
	fogDangerFrame: GuiObject?,
	fogBadgeStroke: UIStroke?,
	dangerBarFill: Frame?,
	dangerStatusText: TextLabel?,
	alertBanner: ImageLabel?,
	alertText: TextLabel?,
	persistentAlertsFrame: Frame?,
	persistentEventSlots: { PersistentEventSlot },
	visiblePersistentCount: number,
	fogBackdrop: ImageLabel?,
	respawnBackdrop: GuiObject?,
	respawnOverlay: Frame?,
	respawnTitleText: TextLabel?,
	respawnTimerText: TextLabel?,
	wipeBackdrop: GuiObject?,
	wipeOverlay: Frame?,
	wipeTitleText: TextLabel?,
	wipeSubText: TextLabel?,
	talismanBackdrop: GuiObject?,
	talismanModal: Frame?,
	talismanCardScale: UIScale?,
	talismanEmblem: ImageLabel?,
	talismanGlow: Frame?,
	talismanStockText: TextLabel?,
	talismanDescText: TextLabel?,
	talismanBarFill: Frame?,
	talismanCountdownText: TextLabel?,
	talismanCountdownScale: UIScale?,
	talismanConfirmBtn: ImageButton?,
	talismanConfirmLabel: TextLabel?,
	talismanDeclineBtn: ImageButton?,
	talismanDeclineLabel: TextLabel?,
	talismanConns: { RBXScriptConnection },
	talismanShowing: boolean,
	talismanAnimTime: number,
	talismanActionSent: boolean,
	talismanLastStock: number?,
	talismanLastCountdownStr: string?,
	dawnBanner: Frame?,
	dawnBackdrop: Frame?,
	dawnBackdropBaseAlpha: number,
	dawnSunrise: ImageLabel?,
	dawnGoalText: TextLabel?,
	dawnGoalStroke: UIStroke?,
	dawnDayText: TextLabel?,
	dawnDayStroke: UIStroke?,
	dawnDecorLines: { DawnDecorLine },
	dawnDecorStrokes: { DawnDecorStroke },
	dawnDiamonds: { DawnDiamondSlot },
	dawnActive: boolean,
	dawnElapsed: number,
	dawnDuration: number,
	dawnDayIndex: number,
	dawnComplete: boolean,
	cityPopFrame: GuiObject?,
	cityPopScale: UIScale?,
	cityPopBackdrop: ImageLabel?,
	cityPopBackdropBaseTrans: number,
	cityPopIcon: ImageLabel?,
	cityPopText: TextLabel?,
	cityPopStroke: UIStroke?,
	cityPopStrokeBaseTrans: number,
	cityPopDecorLines: { DawnDecorLine },
	cityPopDecorStrokes: { DawnDecorStroke },
	cityPopDiamonds: { CityPopDiamondSlot },
	cityPopAlpha: number,
	cityPopFlash: number,
	lastCityPop: number?,
	lastCityPopMax: number?,
	lastCityPopFilled: number?,
	lastCityPopPlainText: string?,
	lastCityPopFormatted: string?,
	alertEndsAt: number,
	alertTextId: GameTexts.TextId?,
	lastAlertBannerY: number?,
	pulsePhase: number,
	fogRedIntensity: number,
	fogPulsePhase: number,
}, HorrorHudView))

local ShowFogDangerCard = false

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

local function BasementEventIconAttr(kind: HorrorTypes.BasementEventKind): string
	if kind == "WallRitual" then
		return "WallRitualIcon"
	elseif kind == "MonsterB" then
		return "MonsterBIcon"
	elseif kind == "MutatingCorpse" then
		return "MutatingCorpseIcon"
	elseif kind == "MonsterEgg" then
		return "MonsterEggIcon"
	elseif kind == "MonsterA" then
		return "MonsterAIcon"
	end
	return "MonsterCIcon"
end

local function FormatEntryText(label: TextLabel, entry: GameTexts.Entry, args: { string }?): string
	if args ~= nil and #args > 0 then
		local formatFn = (TranslationTool :: any).FormatByKey
		if type(formatFn) == "function" then
			return formatFn(entry.source, entry.key, args)
		end
		local out = entry.source
		for i, val in args do
			out = string.gsub(out, "{" .. tostring(i) .. "}", val)
		end
		return out
	end
	return TranslationTool.Translate(label, entry.source)
end

local function PersistentEventTextId(kind: HorrorTypes.BasementEventKind): GameTexts.TextId
	if kind == "WallRitual" then
		return "HorrorWallPersistentAlert"
	elseif kind == "MonsterEgg" then
		return "HorrorEggPersistentAlert"
	elseif kind == "MonsterB" then
		return "HorrorMonsterB"
	elseif kind == "MonsterC" then
		return "HorrorMonsterC"
	elseif kind == "MonsterA" then
		return "HorrorMonsterAPersistentAlert"
	end
	return "HorrorHudMutating"
end

local function ResolveBasementEventColors(
	eventState: HorrorTypes.BasementEventHudState,
	pulsePhase: number
): (Color3, Color3)
	local pulse = 0.5 + 0.5 * math.sin(pulsePhase * 2.1)
	local kind = eventState.kind
	if kind == "WallRitual" then
		local base = Color3.fromRGB(220, 52, 86)
		local barColor = if eventState.urgent then base:Lerp(Color3.fromRGB(255, 95, 118), pulse) else base
		return barColor, Color3.fromRGB(245, 85, 115)
	elseif kind == "MonsterB" then
		local barColor = Color3.fromRGB(205, 36, 62):Lerp(Color3.fromRGB(255, 76, 98), pulse)
		return barColor, Color3.fromRGB(255, 70, 95)
	elseif kind == "MutatingCorpse" then
		if eventState.mutatingPhase == "Cocooning" then
			local base = Color3.fromRGB(178, 72, 238)
			local barColor = if eventState.urgent then base:Lerp(Color3.fromRGB(225, 125, 255), pulse) else base
			return barColor, Color3.fromRGB(210, 115, 255)
		end
		local barColor = Color3.fromRGB(155, 52, 225):Lerp(Color3.fromRGB(215, 105, 255), pulse)
		return barColor, Color3.fromRGB(205, 95, 255)
	elseif kind == "MonsterEgg" then
		local base = Color3.fromRGB(228, 68, 165)
		local barColor = if eventState.urgent then base:Lerp(Color3.fromRGB(255, 72, 112), pulse) else base
		return barColor, Color3.fromRGB(255, 95, 195)
	elseif kind == "MonsterA" then
		local base = Color3.fromRGB(56, 118, 178)
		local barColor = base:Lerp(Color3.fromRGB(88, 168, 224), pulse * 0.45)
		return barColor, Color3.fromRGB(110, 195, 245)
	end
	local barColor = Color3.fromRGB(225, 34, 78):Lerp(Color3.fromRGB(255, 88, 125), pulse)
	return barColor, Color3.fromRGB(255, 70, 115)
end

local function SampleHeartbeatPulse(phase: number): number
	local f = phase % 1
	local b1 = math.exp(-((f - 0.14) / 0.07) ^ 2)
	local b2 = 0.65 * math.exp(-((f - 0.34) / 0.08) ^ 2)
	return math.clamp(b1 + b2, 0, 1)
end

local function ResetPersistentSlotVisuals(slot: PersistentEventSlot): ()
	slot.row.Visible = false
	if slot.barFill then
		slot.barFill.Size = UDim2.fromScale(0, 1)
	end
	if slot.cardScale then
		slot.cardScale.Scale = 1
	end
	if slot.cardFrame then
		slot.cardFrame.Position = UDim2.fromScale(0.5, 0.5)
	end
	if slot.icon then
		slot.icon.Rotation = 0
	end
	if slot.flashOverlay then
		slot.flashOverlay.BackgroundTransparency = 1
	end
	if slot.sweepOverlay then
		slot.sweepOverlay.Visible = false
	end
end

local function HidePersistentEvents(self: View): ()
	for _, slot in self.persistentEventSlots do
		ResetPersistentSlotVisuals(slot)
	end
	if self.persistentAlertsFrame then
		self.persistentAlertsFrame.Visible = false
	end
	self.visiblePersistentCount = 0
end

local function UpdatePersistentEvents(
	self: View,
	phase: HorrorTypes.PhaseKind,
	isDawnBlocked: boolean,
	basementEvents: { HorrorTypes.BasementEventHudState }?
): number
	local frame = self.persistentAlertsFrame
	if not frame or phase == "WipeResetting" or phase == "Settling" or not basementEvents then
		HidePersistentEvents(self)
		return 0
	end

	local visibleCount = 0
	for i, slot in self.persistentEventSlots do
		local ev = basementEvents[i]
		if ev then
			visibleCount += 1
			slot.row.Visible = true
			if slot.icon then
				local iconAsset = frame:GetAttribute(BasementEventIconAttr(ev.kind))
				local resolvedIcon: string? = if typeof(iconAsset) == "string" and iconAsset ~= ""
					then iconAsset
					elseif ev.kind == "MonsterA" then "rbxassetid://125823120305631"
					else nil
				if resolvedIcon and slot.icon.Image ~= resolvedIcon then
					slot.icon.Image = resolvedIcon
				end
			end

			local highDanger = ev.kind ~= "MonsterA" and (isDawnBlocked or ev.urgent == true)
			local barColor, strokeColor = ResolveBasementEventColors(ev, self.pulsePhase)
			if slot.barFill then
				slot.barFill.Size = UDim2.fromScale(math.clamp(ev.ratio, 0, 1), 1)
				slot.barFill.BackgroundColor3 = barColor
			end

			local flashPulse = 0.5 + 0.5 * math.sin(self.pulsePhase * 2.6)
			local slowPulse = 0.5 + 0.5 * math.sin(self.pulsePhase * 1.15)
			if slot.cardScale then
				if highDanger then
					local hb = SampleHeartbeatPulse(self.pulsePhase * 0.24)
					slot.cardScale.Scale = 1 + 0.055 * hb
				else
					slot.cardScale.Scale = 1 + 0.022 * slowPulse
				end
			end
			if slot.cardFrame then
				if highDanger then
					slot.cardFrame.Position = UDim2.new(
						0.5,
						math.sin(self.pulsePhase * 11.5) * 2.5,
						0.5,
						math.cos(self.pulsePhase * 15.0) * 1.5
					)
				else
					slot.cardFrame.Position = UDim2.fromScale(0.5, 0.5)
				end
			end
			if slot.icon then
				if highDanger then
					slot.icon.Rotation = math.sin(self.pulsePhase * 4.2) * 7
				else
					slot.icon.Rotation = math.sin(self.pulsePhase * 1.6) * 2.5
				end
			end
			if slot.flashOverlay then
				if highDanger then
					slot.flashOverlay.BackgroundTransparency = 0.66 + 0.26 * (1 - flashPulse)
				else
					slot.flashOverlay.BackgroundTransparency = 0.84 + 0.12 * (1 - slowPulse)
				end
			end
			if slot.sweepOverlay then
				local sweepSpeed = if highDanger then 0.22 else 0.13
				local sweepT = (self.pulsePhase * sweepSpeed + (i - 1) * 0.35) % 1.4
				if sweepT <= 1 then
					slot.sweepOverlay.Visible = true
					slot.sweepOverlay.Position = UDim2.new(sweepT * 1.35 - 0.25, 0, 0.5, 0)
				else
					slot.sweepOverlay.Visible = false
				end
			end

			if slot.stroke then
				if ev.kind == "MonsterA" then
					slot.stroke.Color = strokeColor:Lerp(Color3.fromRGB(185, 228, 255), slowPulse * 0.35)
					slot.stroke.Transparency = 0.08 + 0.14 * (1 - slowPulse)
				elseif isDawnBlocked then
					slot.stroke.Color = Color3.fromRGB(255, 58, 86):Lerp(Color3.fromRGB(255, 224, 232), flashPulse)
					slot.stroke.Transparency = 0.01 + 0.22 * (1 - flashPulse)
				elseif ev.urgent then
					slot.stroke.Color = strokeColor:Lerp(Color3.fromRGB(255, 220, 230), flashPulse * 0.8)
					slot.stroke.Transparency = 0.02 + 0.24 * (1 - flashPulse)
				else
					slot.stroke.Color = strokeColor:Lerp(Color3.fromRGB(255, 200, 218), slowPulse * 0.4)
					slot.stroke.Transparency = 0.06 + 0.16 * (1 - slowPulse)
				end
			end

			local targetTextId: GameTexts.TextId = PersistentEventTextId(ev.kind)
			if slot.alertText then
				if slot.lastTextId ~= targetTextId then
					slot.lastTextId = targetTextId
					self.texts:Bind(slot.alertText, { textId = targetTextId })
				end
				slot.alertText.TextColor3 = if highDanger
					then Color3.fromRGB(255, 248, 250):Lerp(Color3.fromRGB(255, 148, 168), flashPulse)
					else Color3.fromRGB(255, 244, 246)
			end

			local valText = ev.valueText
			local hasValue = valText ~= nil and valText ~= ""
			if slot.valueText then
				slot.valueText.Visible = hasValue
				if hasValue and valText then
					if slot.lastValueText ~= valText then
						slot.lastValueText = valText
						slot.valueText.Text = valText
						TextFitting.FitTextLabel(slot.valueText)
					end
					slot.valueText.TextColor3 = if highDanger
						then Color3.fromRGB(255, 232, 136):Lerp(Color3.fromRGB(255, 92, 114), flashPulse)
						else Color3.fromRGB(255, 232, 168)
				elseif not hasValue then
					slot.lastValueText = nil
				end
			end
			if slot.alertText and slot.lastHasValue ~= hasValue then
				slot.lastHasValue = hasValue
				slot.alertText.Size = if hasValue then UDim2.fromOffset(486, 54) else UDim2.fromOffset(588, 54)
			end
		else
			ResetPersistentSlotVisuals(slot)
		end
	end

	self.visiblePersistentCount = visibleCount
	frame.Visible = visibleCount > 0
	return visibleCount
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
	local topOccupied = (self.paintFrame ~= nil and self.paintFrame.Visible)
		or (self.wallRitualPercentText ~= nil and self.wallRitualPercentText.Visible)
	local persistentBaseY = if topOccupied then 156 else 124
	if self.persistentAlertsFrame then
		self.persistentAlertsFrame.Position = UDim2.fromOffset(960, persistentBaseY)
	end
	local y: number
	if topOccupied then
		local visibleCount = self.visiblePersistentCount
		if visibleCount > 0 then
			y = persistentBaseY + visibleCount * 68 + math.max(0, visibleCount - 1) * 10 + 12
		else
			local avoidY = banner:GetAttribute("PaintAvoidY")
			y = if typeof(avoidY) == "number" then avoidY else 158
		end
	else
		local defaultY = banner:GetAttribute("DefaultY")
		y = if typeof(defaultY) == "number" then defaultY else 28
	end
	if self.lastAlertBannerY == y then
		return
	end
	self.lastAlertBannerY = y
	banner.Position = UDim2.fromOffset(960, y)
end

function HorrorHudView.new(gui: ScreenGui): View
	local texts = ProcessingText.new()
	local center = gui:FindFirstChild("CenterFrame")
	local horrorCanvas = gui:FindFirstChild("HorrorOverlayCanvas")

	local paintFrame = if center then center:FindFirstChild("PaintFrame") else nil
	local wallRitualPercentText = if center then center:FindFirstChild("WallRitualPercentText") else nil
	local topFrame = if center then center:FindFirstChild("DayNightTopFrame") else nil
	local phaseIcon = if topFrame then topFrame:FindFirstChild("PhaseIcon") else nil
	local dayPhaseText = FindDescendantOfType(topFrame, "DayPhaseText", "TextLabel") :: TextLabel?
	local blockedBannerFrame = if topFrame then topFrame:FindFirstChild("BlockedBannerFrame") else nil
	local blockedBannerText = FindDescendantOfType(topFrame, "BlockedBannerText", "TextLabel") :: TextLabel?
	local fogDangerFrame = if topFrame then topFrame:FindFirstChild("FogDangerFrame") else nil
	local fogBadgeStroke = FindDescendantOfType(fogDangerFrame, "BadgeStroke", "UIStroke") :: UIStroke?
	local dangerBarFill = FindDescendantOfType(fogDangerFrame, "DangerBarFill", "Frame") :: Frame?
	local dangerStatusText = FindDescendantOfType(fogDangerFrame, "DangerStatusText", "TextLabel") :: TextLabel?
	local alertBanner = if center then center:FindFirstChild("HorrorAlertBanner") else nil
	local alertText = FindDescendantOfType(alertBanner, "AlertText", "TextLabel") :: TextLabel?
	local persistentAlertsInst = if center then center:FindFirstChild("HorrorPersistentAlerts") else nil
	local persistentAlertsFrame = if persistentAlertsInst and persistentAlertsInst:IsA("Frame") then persistentAlertsInst else nil
	local persistentEventSlots: { PersistentEventSlot } = {}
	if persistentAlertsFrame then
		persistentAlertsFrame.Visible = false
		for _, rowName in { "EventRow1", "EventRow2" } do
			local rowInst = persistentAlertsFrame:FindFirstChild(rowName)
			if rowInst and rowInst:IsA("Frame") then
				rowInst.Visible = false
				local strokeInst = rowInst:FindFirstChild("RowStroke")
				local barFillInst = FindDescendantOfType(rowInst, "EventBarFill", "Frame") :: Frame?
				if barFillInst then
					barFillInst.Size = UDim2.fromScale(0, 1)
				end
				local cardInst = rowInst:FindFirstChild("CardFrame")
				local cardFrame = if cardInst and cardInst:IsA("Frame") then cardInst else nil
				local cardScaleInst = if cardFrame then cardFrame:FindFirstChild("CardScale") else nil
				local slotStrokeInst = if cardFrame then cardFrame:FindFirstChild("RowStroke") else rowInst:FindFirstChild("RowStroke")
				local slot: PersistentEventSlot = {
					row = rowInst,
					cardFrame = cardFrame,
					cardScale = if cardScaleInst and cardScaleInst:IsA("UIScale") then cardScaleInst else nil,
					stroke = if slotStrokeInst and slotStrokeInst:IsA("UIStroke") then slotStrokeInst else nil,
					barFill = barFillInst,
					flashOverlay = FindDescendantOfType(rowInst, "DangerFlashOverlay", "Frame") :: Frame?,
					sweepOverlay = FindDescendantOfType(rowInst, "SweepOverlay", "Frame") :: Frame?,
					icon = FindDescendantOfType(rowInst, "EventIcon", "ImageLabel") :: ImageLabel?,
					alertText = FindDescendantOfType(rowInst, "AlertText", "TextLabel") :: TextLabel?,
					valueText = FindDescendantOfType(rowInst, "ValueText", "TextLabel") :: TextLabel?,
					lastTextId = nil :: GameTexts.TextId?,
					lastValueText = nil :: string?,
					lastHasValue = nil :: boolean?,
				}
				ResetPersistentSlotVisuals(slot)
				table.insert(persistentEventSlots, slot)
			end
		end
	end

	local fogBackdrop = gui:FindFirstChild("FogVignetteBackdrop")
	local respawnBackdrop = gui:FindFirstChild("RespawnBackdrop")
	local wipeBackdrop = gui:FindFirstChild("WipeResetBackdrop")
	local talismanBackdrop = gui:FindFirstChild("TalismanBackdrop")

	local respawnOverlay = if horrorCanvas then horrorCanvas:FindFirstChild("RespawnOverlayFrame") else nil
	local respawnTitleText = FindDescendantOfType(respawnOverlay, "RespawnTitleText", "TextLabel") :: TextLabel?
	local respawnTimerText = FindDescendantOfType(respawnOverlay, "RespawnTimerText", "TextLabel") :: TextLabel?

	local wipeOverlay = if horrorCanvas then horrorCanvas:FindFirstChild("WipeResetOverlayFrame") else nil
	local wipeTitleText = FindDescendantOfType(wipeOverlay, "WipeTitleText", "TextLabel") :: TextLabel?
	local wipeSubText = FindDescendantOfType(wipeOverlay, "WipeSubText", "TextLabel") :: TextLabel?

	local talismanModal = if horrorCanvas then horrorCanvas:FindFirstChild("ReviveTalismanModal") else nil
	local talismanCard = if talismanModal then talismanModal:FindFirstChild("ModalCard") else nil
	local talismanCardScaleInst = if talismanCard then talismanCard:FindFirstChild("CardScale") else nil
	local talismanCardScale = if talismanCardScaleInst and talismanCardScaleInst:IsA("UIScale") then talismanCardScaleInst else nil
	local talismanEmblemInst = if talismanCard then talismanCard:FindFirstChild("TalismanEmblem") else nil
	local talismanEmblem = if talismanEmblemInst and talismanEmblemInst:IsA("ImageLabel") then talismanEmblemInst else nil
	local talismanGlowInst = if talismanCard then talismanCard:FindFirstChild("EmblemGlow") else nil
	local talismanGlow = if talismanGlowInst and talismanGlowInst:IsA("Frame") then talismanGlowInst else nil
	local talismanStockText = FindDescendantOfType(talismanCard, "StockText", "TextLabel") :: TextLabel?
	local talismanDescText = FindDescendantOfType(talismanCard, "DescText", "TextLabel") :: TextLabel?
	local talismanBarFillInst = FindDescendantOfType(talismanCard, "CountdownBarFill", "Frame")
	local talismanBarFill = if talismanBarFillInst and talismanBarFillInst:IsA("Frame") then talismanBarFillInst else nil
	local talismanCountdownText = FindDescendantOfType(talismanCard, "CountdownText", "TextLabel") :: TextLabel?
	local talismanCountdownScaleInst = if talismanCountdownText then talismanCountdownText:FindFirstChild("CountdownScale") else nil
	local talismanCountdownScale = if talismanCountdownScaleInst and talismanCountdownScaleInst:IsA("UIScale") then talismanCountdownScaleInst else nil
	local talismanConfirmBtn = if talismanCard then talismanCard:FindFirstChild("ConfirmButton") else nil
	local talismanConfirmLabel = FindDescendantOfType(talismanConfirmBtn, "ConfirmLabel", "TextLabel") :: TextLabel?
	local talismanDeclineBtn = if talismanCard then talismanCard:FindFirstChild("DeclineButton") else nil
	local talismanDeclineLabel = FindDescendantOfType(talismanDeclineBtn, "DeclineLabel", "TextLabel") :: TextLabel?

	local dawnBannerInst = if center then center:FindFirstChild("SurvivalDawnBanner") else nil
	local dawnBanner = if dawnBannerInst and dawnBannerInst:IsA("Frame") then dawnBannerInst else nil
	local dawnBackdropInst = if dawnBanner then dawnBanner:FindFirstChild("BackdropFrame") else nil
	local dawnBackdrop = if dawnBackdropInst and dawnBackdropInst:IsA("Frame") then dawnBackdropInst else nil
	local dawnBackdropBaseAlpha = if dawnBackdrop then dawnBackdrop.BackgroundTransparency else 0.22
	local dawnSunriseInst = if dawnBanner then dawnBanner:FindFirstChild("SunriseIcon") else nil
	local dawnSunrise = if dawnSunriseInst and dawnSunriseInst:IsA("ImageLabel") then dawnSunriseInst else nil
	local dawnGoalText = FindDescendantOfType(dawnBanner, "GoalText", "TextLabel") :: TextLabel?
	local dawnGoalStroke = if dawnGoalText then dawnGoalText:FindFirstChildOfClass("UIStroke") else nil
	local dawnDayText = FindDescendantOfType(dawnBanner, "DayMainText", "TextLabel") :: TextLabel?
	local dawnDayStroke = if dawnDayText then dawnDayText:FindFirstChildOfClass("UIStroke") else nil

	local dawnDecorLines: { DawnDecorLine } = {}
	local dawnDecorStrokes: { DawnDecorStroke } = {}
	if dawnBanner then
		for _, lineName in { "TopLeftLine", "TopRightLine", "BottomLeftLine", "BottomRightLine" } do
			local line = dawnBanner:FindFirstChild(lineName)
			if line and line:IsA("Frame") then
				table.insert(dawnDecorLines, { frame = line, baseAlpha = line.BackgroundTransparency })
			end
		end
		for _, dotName in { "TopLeftDot", "TopRightDot", "BottomLeftDot", "BottomRightDot" } do
			local dot = dawnBanner:FindFirstChild(dotName)
			local stroke = if dot then dot:FindFirstChildOfClass("UIStroke") else nil
			if stroke then
				table.insert(dawnDecorStrokes, { stroke = stroke, baseAlpha = stroke.Transparency })
			end
		end
	end

	local dawnDiamonds: { DawnDiamondSlot } = {}
	local diamondsRow = if dawnBanner then dawnBanner:FindFirstChild("DiamondsRow") else nil
	if diamondsRow then
		for i = 1, HorrorRules.SurvivalDays do
			local d = diamondsRow:FindFirstChild("Diamond" .. tostring(i))
			if d and d:IsA("ImageLabel") then
				local pScale = d:FindFirstChild("PulseScale")
				table.insert(dawnDiamonds, {
					image = d,
					scale = if pScale and pScale:IsA("UIScale") then pScale else nil,
				})
			end
		end
	end

	if respawnTitleText then
		texts:Bind(respawnTitleText, { textId = "HorrorRespawnTitle" })
	end
	if wipeTitleText then
		texts:Bind(wipeTitleText, { textId = "HorrorWipeBanner" })
	end
	if wipeSubText then
		texts:Bind(wipeSubText, { textId = "HorrorWipeResetting" })
	end

	local cityPopInst = if center then center:FindFirstChild("CityPopulationFrame") else nil
	local cityPopFrame = if cityPopInst and cityPopInst:IsA("GuiObject") then cityPopInst else nil
	local cityPopScaleInst = if cityPopFrame then cityPopFrame:FindFirstChild("PopScale") else nil
	local cityPopScale = if cityPopScaleInst and cityPopScaleInst:IsA("UIScale") then cityPopScaleInst else nil
	local cityPopBackdropInst = if cityPopFrame then cityPopFrame:FindFirstChild("BackdropImage") else nil
	local cityPopBackdrop = if cityPopBackdropInst and cityPopBackdropInst:IsA("ImageLabel") then cityPopBackdropInst else nil
	local cityPopBackdropBaseTrans = if cityPopBackdrop then cityPopBackdrop.ImageTransparency else 0.12
	local cityPopIconInst = if cityPopFrame then cityPopFrame:FindFirstChild("PeopleIcon") else nil
	local cityPopIcon = if cityPopIconInst and cityPopIconInst:IsA("ImageLabel") then cityPopIconInst else nil
	local cityPopText = FindDescendantOfType(cityPopFrame, "PopulationText", "TextLabel") :: TextLabel?
	local cityPopStroke = if cityPopText then cityPopText:FindFirstChildOfClass("UIStroke") else nil
	local cityPopStrokeBaseTrans = if cityPopStroke then cityPopStroke.Transparency else 0.08
	local cityPopDecorLines: { DawnDecorLine } = {}
	local cityPopDecorStrokes: { DawnDecorStroke } = {}
	local cityPopDiamonds: { CityPopDiamondSlot } = {}
	if cityPopFrame then
		for _, lineName in { "TopLeftLine", "TopRightLine", "BottomLeftLine", "BottomRightLine" } do
			local line = cityPopFrame:FindFirstChild(lineName)
			if line and line:IsA("Frame") then
				table.insert(cityPopDecorLines, { frame = line, baseAlpha = line.BackgroundTransparency })
			end
		end
		for _, dotName in { "TopLeftDot", "TopRightDot" } do
			local dot = cityPopFrame:FindFirstChild(dotName)
			local stroke = if dot then dot:FindFirstChildOfClass("UIStroke") else nil
			if stroke then
				table.insert(cityPopDecorStrokes, { stroke = stroke, baseAlpha = stroke.Transparency })
			end
		end
		local popDiamondsRow = cityPopFrame:FindFirstChild("DiamondsRow")
		if popDiamondsRow then
			for i = 1, 5 do
				local d = popDiamondsRow:FindFirstChild("Diamond" .. tostring(i))
				if d and d:IsA("ImageLabel") then
					local pScale = d:FindFirstChild("PulseScale")
					table.insert(cityPopDiamonds, {
						image = d,
						scale = if pScale and pScale:IsA("UIScale") then pScale else nil,
						pulse = 0,
					})
				end
			end
		end
		cityPopFrame.Visible = false
	end

	return setmetatable({
		gui = gui,
		texts = texts,
		paintFrame = if paintFrame and paintFrame:IsA("GuiObject") then paintFrame else nil,
		wallRitualPercentText = if wallRitualPercentText and wallRitualPercentText:IsA("GuiObject") then wallRitualPercentText else nil,
		topFrame = if topFrame and topFrame:IsA("ImageLabel") then topFrame else nil,
		phaseIcon = if phaseIcon and phaseIcon:IsA("ImageLabel") then phaseIcon else nil,
		dayPhaseText = dayPhaseText,
		blockedBannerFrame = if blockedBannerFrame and blockedBannerFrame:IsA("GuiObject") then blockedBannerFrame else nil,
		blockedBannerText = blockedBannerText,
		fogDangerFrame = if fogDangerFrame and fogDangerFrame:IsA("GuiObject") then fogDangerFrame else nil,
		fogBadgeStroke = fogBadgeStroke,
		dangerBarFill = dangerBarFill,
		dangerStatusText = dangerStatusText,
		alertBanner = if alertBanner and alertBanner:IsA("ImageLabel") then alertBanner else nil,
		alertText = alertText,
		persistentAlertsFrame = persistentAlertsFrame,
		persistentEventSlots = persistentEventSlots,
		visiblePersistentCount = 0,
		fogBackdrop = if fogBackdrop and fogBackdrop:IsA("ImageLabel") then fogBackdrop else nil,
		respawnBackdrop = if respawnBackdrop and respawnBackdrop:IsA("GuiObject") then respawnBackdrop else nil,
		respawnOverlay = if respawnOverlay and respawnOverlay:IsA("Frame") then respawnOverlay else nil,
		respawnTitleText = respawnTitleText,
		respawnTimerText = respawnTimerText,
		wipeBackdrop = if wipeBackdrop and wipeBackdrop:IsA("GuiObject") then wipeBackdrop else nil,
		wipeOverlay = if wipeOverlay and wipeOverlay:IsA("Frame") then wipeOverlay else nil,
		wipeTitleText = wipeTitleText,
		wipeSubText = wipeSubText,
		talismanBackdrop = if talismanBackdrop and talismanBackdrop:IsA("GuiObject") then talismanBackdrop else nil,
		talismanModal = if talismanModal and talismanModal:IsA("Frame") then talismanModal else nil,
		talismanCardScale = talismanCardScale,
		talismanEmblem = talismanEmblem,
		talismanGlow = talismanGlow,
		talismanStockText = talismanStockText,
		talismanDescText = talismanDescText,
		talismanBarFill = talismanBarFill,
		talismanCountdownText = talismanCountdownText,
		talismanCountdownScale = talismanCountdownScale,
		talismanConfirmBtn = if talismanConfirmBtn and talismanConfirmBtn:IsA("ImageButton") then talismanConfirmBtn else nil,
		talismanConfirmLabel = talismanConfirmLabel,
		talismanDeclineBtn = if talismanDeclineBtn and talismanDeclineBtn:IsA("ImageButton") then talismanDeclineBtn else nil,
		talismanDeclineLabel = talismanDeclineLabel,
		talismanConns = {},
		talismanShowing = false,
		talismanAnimTime = 0,
		talismanActionSent = false,
		talismanLastStock = nil,
		talismanLastCountdownStr = nil,
		dawnBanner = dawnBanner,
		dawnBackdrop = dawnBackdrop,
		dawnBackdropBaseAlpha = dawnBackdropBaseAlpha,
		dawnSunrise = dawnSunrise,
		dawnGoalText = dawnGoalText,
		dawnGoalStroke = dawnGoalStroke,
		dawnDayText = dawnDayText,
		dawnDayStroke = dawnDayStroke,
		dawnDecorLines = dawnDecorLines,
		dawnDecorStrokes = dawnDecorStrokes,
		dawnDiamonds = dawnDiamonds,
		dawnActive = false,
		dawnElapsed = 0,
		dawnDuration = 4,
		dawnDayIndex = 1,
		dawnComplete = false,
		cityPopFrame = cityPopFrame,
		cityPopScale = cityPopScale,
		cityPopBackdrop = cityPopBackdrop,
		cityPopBackdropBaseTrans = cityPopBackdropBaseTrans,
		cityPopIcon = cityPopIcon,
		cityPopText = cityPopText,
		cityPopStroke = cityPopStroke,
		cityPopStrokeBaseTrans = cityPopStrokeBaseTrans,
		cityPopDecorLines = cityPopDecorLines,
		cityPopDecorStrokes = cityPopDecorStrokes,
		cityPopDiamonds = cityPopDiamonds,
		cityPopAlpha = 0,
		cityPopFlash = 0,
		lastCityPop = nil,
		lastCityPopMax = nil,
		lastCityPopFilled = nil,
		lastCityPopPlainText = nil,
		lastCityPopFormatted = nil,
		alertEndsAt = 0,
		alertTextId = nil,
		lastAlertBannerY = nil,
		pulsePhase = 0,
		fogRedIntensity = 0,
		fogPulsePhase = 0,
	}, HorrorHudView)
end

local function ApplyDawnBannerAlpha(self: View, alpha01: number): ()
	local a = math.clamp(alpha01, 0, 1)
	if self.dawnBackdrop then
		self.dawnBackdrop.BackgroundTransparency = 1 - (1 - self.dawnBackdropBaseAlpha) * a
	end
	if self.dawnSunrise then
		self.dawnSunrise.ImageTransparency = 1 - a
	end
	if self.dawnGoalText then
		self.dawnGoalText.TextTransparency = 1 - a
	end
	if self.dawnGoalStroke then
		self.dawnGoalStroke.Transparency = 1 - a
	end
	if self.dawnDayText then
		self.dawnDayText.TextTransparency = 1 - a
	end
	if self.dawnDayStroke then
		self.dawnDayStroke.Transparency = 1 - a
	end
	for _, entry in self.dawnDecorLines do
		entry.frame.BackgroundTransparency = 1 - (1 - entry.baseAlpha) * a
	end
	for _, entry in self.dawnDecorStrokes do
		entry.stroke.Transparency = 1 - (1 - entry.baseAlpha) * a
	end
	for _, slot in self.dawnDiamonds do
		slot.image.ImageTransparency = 1 - a
	end
end

local function ResolveDiamondIcons(banner: Frame): (string, string, string)
	local filled = banner:GetAttribute("FilledIcon")
	local active = banner:GetAttribute("ActiveIcon")
	local empty = banner:GetAttribute("EmptyIcon")
	return if typeof(filled) == "string" then filled else "",
		if typeof(active) == "string" then active else "",
		if typeof(empty) == "string" then empty else ""
end

local function ResetDawnBanner(self: View): ()
	self.dawnActive = false
	self.dawnElapsed = 0
	for _, slot in self.dawnDiamonds do
		if slot.scale then
			slot.scale.Scale = 1
		end
	end
	if self.dawnBanner then
		self.dawnBanner.Visible = false
	end
end

local function ResolveColorAttribute(inst: Instance?, attrName: string, fallback: Color3): Color3
	if inst then
		local value = inst:GetAttribute(attrName)
		if typeof(value) == "Color3" then
			return value
		end
	end
	return fallback
end

local function FormatNumberWithCommas(value: number): string
	local rounded = math.floor(value)
	local sign = if rounded < 0 then "-" else ""
	local formatted = tostring(math.abs(rounded))
	while true do
		local nextStr, count = string.gsub(formatted, "^(%d+)(%d%d%d)", "%1,%2")
		formatted = nextStr
		if count == 0 then
			break
		end
	end
	return sign .. formatted
end

local function Color3ToHex(color: Color3): string
	local r = math.clamp(math.round(color.R * 255), 0, 255)
	local g = math.clamp(math.round(color.G * 255), 0, 255)
	local b = math.clamp(math.round(color.B * 255), 0, 255)
	return string.format("#%02X%02X%02X", r, g, b)
end

local function ComputeCityPopFilledDiamonds(current: number, maxVal: number, totalSlots: number): number
	if current <= 0 or maxVal <= 0 or totalSlots <= 0 then
		return 0
	end
	return math.clamp(math.ceil((current / maxVal) * totalSlots), 1, totalSlots)
end

local function ApplyCityPopAlpha(self: View, alpha01: number): ()
	local a = math.clamp(alpha01, 0, 1)
	if self.cityPopBackdrop then
		self.cityPopBackdrop.ImageTransparency = 1 - (1 - self.cityPopBackdropBaseTrans) * a
	end
	if self.cityPopIcon then
		self.cityPopIcon.ImageTransparency = 1 - a
	end
	if self.cityPopText then
		self.cityPopText.TextTransparency = 1 - a
	end
	if self.cityPopStroke then
		self.cityPopStroke.Transparency = 1 - (1 - self.cityPopStrokeBaseTrans) * a
	end
	for _, entry in self.cityPopDecorLines do
		entry.frame.BackgroundTransparency = 1 - (1 - entry.baseAlpha) * a
	end
	for _, entry in self.cityPopDecorStrokes do
		entry.stroke.Transparency = 1 - (1 - entry.baseAlpha) * a
	end
	for _, slot in self.cityPopDiamonds do
		slot.image.ImageTransparency = 1 - a
	end
end

local function ResetCityPopulation(self: View): ()
	self.cityPopAlpha = 0
	self.cityPopFlash = 0
	if self.cityPopScale then
		self.cityPopScale.Scale = 1
	end
	for _, slot in self.cityPopDiamonds do
		slot.pulse = 0
		if slot.scale then
			slot.scale.Scale = 1
		end
	end
	if self.cityPopFrame then
		self.cityPopFrame.Visible = false
	end
	ApplyCityPopAlpha(self, 0)
	if self.cityPopText then
		self.cityPopText.TextColor3 = ResolveColorAttribute(self.cityPopFrame, "MaxValueColor", Color3.fromRGB(246, 248, 252))
	end
end

local function UpdateCityPopulation(
	self: View,
	dt: number,
	phase: HorrorTypes.PhaseKind,
	isFirstFloor: boolean?,
	cityPopulation: number?,
	cityPopulationMax: number?
): ()
	local frame = self.cityPopFrame
	if not frame then
		return
	end
	if cityPopulation ~= nil and cityPopulationMax ~= nil then
		local maxVal = math.max(1, math.floor(cityPopulationMax))
		local current = math.clamp(math.floor(cityPopulation), 0, maxVal)
		if self.lastCityPop ~= nil and current < self.lastCityPop then
			self.cityPopFlash = 1
		end
		self.lastCityPop = current
		self.lastCityPopMax = maxVal

		local totalSlots = #self.cityPopDiamonds
		if totalSlots > 0 then
			local filledCount = ComputeCityPopFilledDiamonds(current, maxVal, totalSlots)
			if self.lastCityPopFilled ~= filledCount then
				local prevFilled = self.lastCityPopFilled
				self.lastCityPopFilled = filledCount
				if prevFilled ~= nil and filledCount < prevFilled then
					for i = filledCount + 1, prevFilled do
						local slot = self.cityPopDiamonds[i]
						if slot then
							slot.pulse = 1
						end
					end
				end
				local filledAttr = frame:GetAttribute("FilledIcon")
				local emptyAttr = frame:GetAttribute("EmptyIcon")
				local filledIcon = if typeof(filledAttr) == "string" then filledAttr else ""
				local emptyIcon = if typeof(emptyAttr) == "string" then emptyAttr else ""
				for i, slot in self.cityPopDiamonds do
					local targetIcon = if i <= filledCount then filledIcon else emptyIcon
					if targetIcon ~= "" then
						slot.image.Image = targetIcon
					end
				end
			end
		end
	end

	local paintOpen = self.paintFrame ~= nil and self.paintFrame.Visible
	local alertOpen = self.alertBanner ~= nil and self.alertBanner.Visible
	local persistentOpen = self.visiblePersistentCount > 0
	local dawnOpen = self.dawnActive or (self.dawnBanner ~= nil and self.dawnBanner.Visible)
	local roundEnded = phase == "WipeResetting" or phase == "Settling"
	local shouldShow = isFirstFloor == true
		and not paintOpen
		and not alertOpen
		and not persistentOpen
		and not dawnOpen
		and not roundEnded
		and self.lastCityPop ~= nil

	if persistentOpen then
		self.cityPopAlpha = 0
	else
		local targetAlpha = if shouldShow then 1 else 0
		local fadeSeconds = if shouldShow then 0.22 else 0.18
		local step = math.max(0, dt) / fadeSeconds
		if self.cityPopAlpha < targetAlpha then
			self.cityPopAlpha = math.min(targetAlpha, self.cityPopAlpha + step)
		elseif self.cityPopAlpha > targetAlpha then
			self.cityPopAlpha = math.max(targetAlpha, self.cityPopAlpha - step)
		end
	end

	local alpha = self.cityPopAlpha
	frame.Visible = alpha > 0.01
	ApplyCityPopAlpha(self, alpha)

	if self.cityPopFlash > 0 then
		self.cityPopFlash = math.max(0, self.cityPopFlash - math.max(0, dt) / 0.35)
	end
	local flash = self.cityPopFlash
	if self.cityPopScale then
		self.cityPopScale.Scale = if flash > 0 then 1 + 0.09 * math.sin(flash * math.pi) else 1
	end
	for _, slot in self.cityPopDiamonds do
		if slot.pulse > 0 then
			slot.pulse = math.max(0, slot.pulse - math.max(0, dt) / 0.32)
		end
		if slot.scale then
			slot.scale.Scale = if slot.pulse > 0 then 1 + 0.28 * math.sin(slot.pulse * math.pi) else 1
		end
	end

	if self.cityPopText and self.lastCityPop ~= nil and self.lastCityPopMax ~= nil then
		local normalValueColor = ResolveColorAttribute(frame, "NormalValueColor", Color3.fromRGB(255, 214, 92))
		local maxValueColor = ResolveColorAttribute(frame, "MaxValueColor", Color3.fromRGB(246, 248, 252))
		local flashValueColor = ResolveColorAttribute(frame, "DecreaseFlashColor", Color3.fromRGB(255, 118, 128))
		local valueColor = if flash > 0 then normalValueColor:Lerp(flashValueColor, flash) else normalValueColor

		local currentStr = FormatNumberWithCommas(self.lastCityPop)
		local maxStr = FormatNumberWithCommas(self.lastCityPopMax)
		local plainText = currentStr .. " / " .. maxStr
		local richText = string.format('<font color="%s">%s</font> / %s', Color3ToHex(valueColor), currentStr, maxStr)

		self.cityPopText.RichText = true
		self.cityPopText.AutoLocalize = false
		self.cityPopText.TextColor3 = maxValueColor
		if self.lastCityPopFormatted ~= richText then
			self.lastCityPopFormatted = richText
			self.cityPopText.Text = richText
			if self.lastCityPopPlainText ~= plainText then
				self.lastCityPopPlainText = plainText
				TextFitting.FitTextLabel(self.cityPopText)
			end
		end
	end
end

local function StepDawnSurvivalBanner(self: View, dt: number): ()
	local banner = self.dawnBanner
	if not self.dawnActive or not banner then
		return
	end
	self.dawnElapsed += math.max(0, dt)
	local t = self.dawnElapsed
	local dur = self.dawnDuration
	if t >= dur then
		ResetDawnBanner(self)
		return
	end

	local fadeOutStart = math.max(0.5, dur - 0.5)
	local alpha = 1
	if t < 0.4 then
		local p = t / 0.4
		alpha = 1 - (1 - p) * (1 - p)
	elseif t >= fadeOutStart then
		local p = math.clamp((t - fadeOutStart) / math.max(0.05, dur - fadeOutStart), 0, 1)
		alpha = 1 - p * p
	end
	ApplyDawnBannerAlpha(self, alpha)

	local filledIcon, activeIcon, _ = ResolveDiamondIcons(banner)
	if not self.dawnComplete then
		local slot = self.dawnDiamonds[self.dawnDayIndex]
		if slot and slot.scale then
			if t < 0.4 then
				slot.scale.Scale = 1
			elseif t < 1.0 then
				local p = (t - 0.4) / 0.6
				if p < 0.45 then
					slot.scale.Scale = 1 + 0.38 * math.sin((p / 0.45) * (math.pi * 0.5))
				else
					slot.scale.Scale = 1.38 - 0.26 * ((p - 0.45) / 0.55)
				end
			else
				slot.scale.Scale = 1.12
			end
		end
	else
		for i, slot in self.dawnDiamonds do
			local startT = 0.4 + (i - 1) * 0.08
			local pulseEndT = startT + 0.26
			local inPulse = t >= startT and t <= pulseEndT
			if inPulse then
				if activeIcon ~= "" and slot.image.Image ~= activeIcon then
					slot.image.Image = activeIcon
				end
				if slot.scale then
					local p = (t - startT) / 0.26
					slot.scale.Scale = 1 + 0.32 * math.sin(p * math.pi)
				end
			else
				if filledIcon ~= "" and slot.image.Image ~= filledIcon then
					slot.image.Image = filledIcon
				end
				if slot.scale then
					slot.scale.Scale = 1
				end
			end
		end
	end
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
		self.alertTextId = textId
	end
	if soundName and soundName ~= "" then
		Sound.Play(soundName, nil, nil, false)
	end
end

function HorrorHudView.ShowDawnSurvivalBanner(self: View, dayIndex: number, isComplete: boolean, duration: number, soundName: string?): ()
	if soundName and soundName ~= "" then
		Sound.Play(soundName, nil, nil, false)
	end
	local banner = self.dawnBanner
	if not banner then
		return
	end

	local clampedDay = math.clamp(dayIndex, 1, HorrorRules.SurvivalDays)
	if self.dawnGoalText then
		self.dawnGoalText.Text = FormatEntryText(self.dawnGoalText, GameTexts.Horror.HorrorSurvivalGoal)
		self.texts:Bind(self.dawnGoalText, { textId = "HorrorSurvivalGoal" })
	end

	local filledIcon, activeIcon, emptyIcon = ResolveDiamondIcons(banner)
	if self.dawnDayText then
		if isComplete then
			self.dawnDayText.RichText = false
			self.dawnDayText.TextColor3 = Color3.fromRGB(255, 228, 132)
			self.dawnDayText.Text = FormatEntryText(self.dawnDayText, GameTexts.Horror.HorrorSurvivalCompleteMain)
			self.texts:Bind(self.dawnDayText, { textId = "HorrorSurvivalCompleteMain" })
		else
			self.texts:Clear(self.dawnDayText)
			self.dawnDayText.RichText = true
			self.dawnDayText.TextColor3 = Color3.fromRGB(255, 247, 230)
			local plainText = FormatEntryText(self.dawnDayText, GameTexts.Horror.HorrorSurvivalDayMain, { tostring(clampedDay) })
			self.dawnDayText.Text = plainText
			local fittedBase = TextFitting.FitTextLabel(self.dawnDayText)
			if fittedBase <= 0 then
				fittedBase = self.dawnDayText.TextSize
			end
			local bigSize = math.max(fittedBase + 4, math.round(fittedBase * 1.35))
			local styledDay = string.format('<font color="#FFD84D" size="%d">%d</font>', bigSize, clampedDay)
			self.dawnDayText.Text = FormatEntryText(self.dawnDayText, GameTexts.Horror.HorrorSurvivalDayMain, { styledDay })
		end
	end

	for i, slot in self.dawnDiamonds do
		if slot.scale then
			slot.scale.Scale = 1
		end
		if isComplete then
			if filledIcon ~= "" then
				slot.image.Image = filledIcon
			end
		elseif i < clampedDay then
			if filledIcon ~= "" then
				slot.image.Image = filledIcon
			end
		elseif i == clampedDay then
			if activeIcon ~= "" then
				slot.image.Image = activeIcon
			end
		else
			if emptyIcon ~= "" then
				slot.image.Image = emptyIcon
			end
		end
	end

	self.dawnActive = true
	self.dawnElapsed = 0
	self.dawnDuration = math.max(1.0, duration)
	self.dawnDayIndex = clampedDay
	self.dawnComplete = isComplete
	ApplyDawnBannerAlpha(self, 0)
	banner.Visible = true
end

function HorrorHudView.IsDawnBannerActive(self: View): boolean
	return self.dawnActive
end

function HorrorHudView.CancelDawnBanner(self: View): ()
	ResetDawnBanner(self)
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

local function ResetTalismanModalState(self: View): ()
	self.talismanShowing = false
	self.talismanAnimTime = 0
	self.talismanActionSent = false
	self.talismanLastStock = nil
	self.talismanLastCountdownStr = nil
	if self.talismanCardScale then
		self.talismanCardScale.Scale = 1
	end
	if self.talismanEmblem then
		self.talismanEmblem.Position = UDim2.fromOffset(380, 8)
	end
	if self.talismanGlow then
		self.talismanGlow.Position = UDim2.fromOffset(380, 8)
	end
	if self.talismanCountdownScale then
		self.talismanCountdownScale.Scale = 1
	end
	if self.talismanBackdrop then
		self.talismanBackdrop.Visible = false
	end
	if self.talismanModal then
		self.talismanModal.Visible = false
	end
end

function HorrorHudView.SetTalismanCallbacks(self: View, onConfirm: () -> (), onDecline: () -> ()): ()
	for _, conn in self.talismanConns do
		conn:Disconnect()
	end
	table.clear(self.talismanConns)
	if self.talismanConfirmBtn then
		table.insert(self.talismanConns, self.talismanConfirmBtn.Activated:Connect(function(): ()
			if self.talismanActionSent then
				return
			end
			self.talismanActionSent = true
			ResetTalismanModalState(self)
			onConfirm()
		end))
	end
	if self.talismanDeclineBtn then
		table.insert(self.talismanConns, self.talismanDeclineBtn.Activated:Connect(function(): ()
			if self.talismanActionSent then
				return
			end
			self.talismanActionSent = true
			ResetTalismanModalState(self)
			onDecline()
		end))
	end
end

function HorrorHudView.UpdateTalismanModal(self: View, pendingEndsAt: number?, stock: number, now: number, phase: HorrorTypes.PhaseKind, dt: number?): boolean
	local show = pendingEndsAt ~= nil
		and now < pendingEndsAt
		and phase ~= "WipeResetting"
		and phase ~= "Settling"
		and not self.talismanActionSent
	if not show then
		if self.talismanShowing or (self.talismanModal ~= nil and self.talismanModal.Visible) then
			ResetTalismanModalState(self)
		end
		self.talismanActionSent = false
		return false
	end

	if not self.talismanShowing then
		self.talismanShowing = true
		self.talismanAnimTime = 0
		self.talismanLastStock = nil
		self.talismanLastCountdownStr = nil
		if self.talismanDescText then
			local invulnSec = math.max(1, math.floor(Config.PermanentTuning.TalismanInvulnSeconds))
			self.texts:Bind(self.talismanDescText, { textId = "ReviveTalismanDesc", args = { tostring(invulnSec) } })
		end
		if self.talismanConfirmLabel then
			self.texts:Bind(self.talismanConfirmLabel, { textId = "ReviveTalismanConfirm" })
		end
		if self.talismanDeclineLabel then
			self.texts:Bind(self.talismanDeclineLabel, { textId = "ReviveTalismanDecline" })
		end
	end

	self.talismanAnimTime += math.max(0, dt or 0)
	local t = self.talismanAnimTime

	if self.talismanBackdrop then
		self.talismanBackdrop.Visible = true
	end
	if self.talismanModal then
		self.talismanModal.Visible = true
	end

	if self.talismanCardScale then
		if t < 0.24 then
			local p = math.clamp(t / 0.24, 0, 1)
			local s = 1.70158
			local u = p - 1
			local back = 1 + (s + 1) * u * u * u + s * u * u
			self.talismanCardScale.Scale = 0.78 + 0.22 * back
		else
			self.talismanCardScale.Scale = 1
		end
	end

	local bobY = 8 + math.sin(t * 2.8) * 5
	if self.talismanEmblem then
		self.talismanEmblem.Position = UDim2.fromOffset(380, bobY)
	end
	if self.talismanGlow then
		self.talismanGlow.Position = UDim2.fromOffset(380, bobY)
		self.talismanGlow.BackgroundTransparency = 0.80 + 0.08 * math.sin(t * 3.4)
	end

	if pendingEndsAt then
		local total = math.max(0.1, Config.PermanentTuning.TalismanConfirmSeconds)
		local rem = math.max(0, pendingEndsAt - now)
		local ratio = math.clamp(rem / total, 0, 1)
		local urgent = rem <= 2.0
		local normalBarCol = Color3.fromRGB(255, 198, 72)
		local urgentBarCol = Color3.fromRGB(255, 68, 92)
		local urgentAlpha = if urgent then math.clamp((2.0 - rem) / 0.45, 0, 1) else 0
		if self.talismanBarFill then
			self.talismanBarFill.Size = UDim2.fromScale(ratio, 1)
			self.talismanBarFill.BackgroundColor3 = normalBarCol:Lerp(urgentBarCol, urgentAlpha)
		end

		local left = math.max(1, math.ceil(rem))
		local countdownStr = string.format("%ds", left)
		if self.talismanCountdownText then
			if self.talismanLastCountdownStr ~= countdownStr then
				self.talismanLastCountdownStr = countdownStr
				self.talismanCountdownText.Text = countdownStr
				TextFitting.FitTextLabel(self.talismanCountdownText)
			end
			local normalTxtCol = Color3.fromRGB(255, 214, 92)
			local urgentTxtCol = Color3.fromRGB(255, 92, 112)
			self.talismanCountdownText.TextColor3 = normalTxtCol:Lerp(urgentTxtCol, urgentAlpha)
		end
		if self.talismanCountdownScale then
			self.talismanCountdownScale.Scale = if urgent then 1 + 0.14 * math.abs(math.sin(t * 7.5)) else 1
		end
	end

	if self.talismanStockText and self.talismanLastStock ~= stock then
		self.talismanLastStock = stock
		self.texts:Bind(self.talismanStockText, { textId = "PermShopTalismanStock", args = { tostring(stock) } })
	end

	return true
end

function HorrorHudView.ClearTransientAlerts(self: View): ()
	self.alertEndsAt = 0
	self.alertTextId = nil
	self.lastAlertBannerY = nil
	self.fogRedIntensity = 0
	self.fogPulsePhase = 0
	ResetDawnBanner(self)
	ResetCityPopulation(self)
	if self.alertBanner then
		self.alertBanner.Visible = false
	end
	HidePersistentEvents(self)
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
	ResetTalismanModalState(self)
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
	ritualPressure: number?,
	horrorTension: number?,
	basementEvents: { HorrorTypes.BasementEventHudState }?,
	isFirstFloor: boolean?,
	cityPopulation: number?,
	cityPopulationMax: number?
): ()
	self.pulsePhase += dt * 4.5
	local remaining = math.max(0, phaseEndsAt - now)

	if self.dayPhaseText then
		local cycle = Config.Horror.Cycle
		if phase == "Day" then
			local clockText = HorrorRules.FormatWorldClockTime(phase, remaining, cycle.DayDuration, cycle.NightDuration, cycle)
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorDayLabel", args = { HorrorRules.SurvivalProgress(dayIndex), clockText } })
		elseif phase == "Night" then
			local clockText = HorrorRules.FormatWorldClockTime(phase, remaining, cycle.DayDuration, cycle.NightDuration, cycle)
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorNightLabel", args = { HorrorRules.SurvivalProgress(dayIndex), clockText } })
		elseif phase == "DawnBlocked" then
			self.texts:Bind(self.dayPhaseText, { textId = "HorrorDawnBlocked", args = { HorrorRules.SurvivalProgress(dayIndex) } })
		elseif phase == "WipeResetting" then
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

	local isDawnBlocked = phase == "DawnBlocked"
	local visiblePersistent = UpdatePersistentEvents(self, phase, isDawnBlocked, basementEvents)
	if visiblePersistent > 0 then
		SyncAlertBannerPosition(self)
	end
	local showBlocked = isDawnBlocked and #blockedReasons > 0 and visiblePersistent == 0
	local nextY = 74

	if self.blockedBannerFrame then
		self.blockedBannerFrame.Visible = showBlocked
		if showBlocked then
			self.blockedBannerFrame.Position = UDim2.fromOffset(330, nextY)
			nextY += 54
		end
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
		local showFogDangerCard = ShowFogDangerCard and fogActive
		self.fogDangerFrame.Visible = showFogDangerCard
		if showFogDangerCard then
			self.fogDangerFrame.Position = UDim2.fromOffset(330, nextY)
			local resetWindow = Config.Horror.FogHunt.BasementResetSeconds
			local isResetting = fogState.safeHideSeconds > 0 and fogState.safeHideSeconds < resetWindow
			if isResetting then
				local resetRatio = math.clamp(1 - fogState.safeHideSeconds / resetWindow, 0, 1)
				local remSec = math.max(1, math.ceil(resetWindow - fogState.safeHideSeconds))
				if self.dangerBarFill then
					self.dangerBarFill.Size = UDim2.fromScale(resetRatio, 1)
					self.dangerBarFill.BackgroundColor3 = Color3.fromRGB(70, 225, 165)
				end
				if self.dangerStatusText then
					self.texts:Bind(self.dangerStatusText, { textId = "HorrorFogDangerResetting", args = { tostring(remSec) } })
				end
				if self.fogBadgeStroke then
					self.fogBadgeStroke.Color = Color3.fromRGB(70, 225, 165)
					self.fogBadgeStroke.Transparency = 0.08
				end
			else
				local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
				local ratio = HorrorRules.ComputeFogDangerRatio(fogState.dangerSeconds, dayCfg.fogChaseSeconds)
				local pct = math.clamp(math.round(ratio * 100), 0, 100)
				local fillColor = Color3.fromRGB(80, 165, 255)
				local badgeColor = Color3.fromRGB(255, 130, 82)
				local badgeTrans = 0.08
				local textId: GameTexts.TextId = "HorrorFogDangerSafe"
				if fogState.stage == "Chase" then
					local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase * 2.2)
					fillColor = Color3.fromRGB(235, 35, 65):Lerp(Color3.fromRGB(255, 95, 115), pulse)
					badgeColor = Color3.fromRGB(255, 45, 75):Lerp(Color3.fromRGB(255, 185, 195), pulse * 0.45)
					badgeTrans = 0.02 + 0.28 * (1 - pulse)
					textId = "HorrorFogDangerChase"
				elseif fogState.stage == "Approach" then
					local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase * 1.8)
					fillColor = Color3.fromRGB(255, 110, 65)
					badgeColor = Color3.fromRGB(255, 110, 65):Lerp(Color3.fromRGB(255, 195, 145), pulse * 0.4)
					badgeTrans = 0.04 + 0.24 * (1 - pulse)
					textId = "HorrorFogDangerApproach"
				elseif fogState.stage == "Warn" then
					fillColor = Color3.fromRGB(255, 195, 70)
					badgeColor = Color3.fromRGB(255, 195, 70)
					textId = "HorrorFogDangerWarn"
				end
				if self.dangerBarFill then
					self.dangerBarFill.Size = UDim2.fromScale(ratio, 1)
					self.dangerBarFill.BackgroundColor3 = fillColor
				end
				if self.fogBadgeStroke then
					self.fogBadgeStroke.Color = badgeColor
					self.fogBadgeStroke.Transparency = badgeTrans
				end
				if self.dangerStatusText then
					self.texts:Bind(self.dangerStatusText, { textId = textId, args = { tostring(pct) } })
				end
			end
		end
	end

	if self.alertBanner and self.alertBanner.Visible then
		SyncAlertBannerPosition(self)
		local escapedChase = self.alertTextId == "HorrorFogChase" and fogState.safeHideSeconds > 0
		if escapedChase or os.clock() >= self.alertEndsAt then
			self.alertBanner.Visible = false
			self.alertTextId = nil
		end
	end

	StepDawnSurvivalBanner(self, dt)
	UpdateCityPopulation(self, dt, phase, isFirstFloor, cityPopulation, cityPopulationMax)

	if self.fogBackdrop then
		local cfg = Config.Horror.FogHunt
		local targetFogRed = 0
		if horrorTension ~= nil then
			targetFogRed = math.clamp(horrorTension, 0, 1)
		elseif fogActive then
			local dayCfg = HorrorRules.ResolveHorrorDayConfig(dayIndex, Config.HorrorDayData, Config.Horror)
			local _, curved = HorrorRules.ComputeFogTension(
				fogState.dangerSeconds,
				dayCfg.fogChaseSeconds,
				fogState.safeHideSeconds,
				cfg.HeartbeatCurveExponent
			)
			targetFogRed = curved
		end
		self.fogRedIntensity = HorrorRules.StepSmoothIntensity(
			self.fogRedIntensity,
			targetFogRed,
			dt,
			cfg.HeartbeatFadeInSeconds,
			cfg.HeartbeatFadeOutSeconds
		)
		local ritualAlpha = if ritualPressure ~= nil then math.clamp(ritualPressure, 0, 1) else 0
		if self.fogRedIntensity > 0.005 then
			local pulseHz = cfg.RedVignetteMinPulseHz + (cfg.RedVignetteMaxPulseHz - cfg.RedVignetteMinPulseHz) * self.fogRedIntensity
			self.fogPulsePhase = (self.fogPulsePhase + dt * pulseHz) % 1
			local pulse = SampleHeartbeatPulse(self.fogPulsePhase)
			local baseAlpha = cfg.RedVignetteMinTransparency + (cfg.RedVignetteMaxTransparency - cfg.RedVignetteMinTransparency) * self.fogRedIntensity
			local pulseAmp = cfg.RedVignettePulseMinAmplitude + (cfg.RedVignettePulseMaxAmplitude - cfg.RedVignettePulseMinAmplitude) * self.fogRedIntensity
			self.fogBackdrop.Visible = true
			self.fogBackdrop.ImageColor3 = cfg.RedVignetteMinColor:Lerp(cfg.RedVignetteMaxColor, self.fogRedIntensity)
			self.fogBackdrop.ImageTransparency = math.clamp(baseAlpha - pulseAmp * pulse, 0.08, 0.96)
		else
			self.fogRedIntensity = 0
			self.fogPulsePhase = 0
			if ritualAlpha > 0.15 then
				local intensity = (ritualAlpha - 0.15) / 0.85
				local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase * (1.1 + ritualAlpha * 1.3))
				self.fogBackdrop.Visible = true
				self.fogBackdrop.ImageColor3 = Color3.fromRGB(165, 16, 28)
				self.fogBackdrop.ImageTransparency = math.clamp(0.90 - intensity * 0.50 - 0.10 * pulse * intensity, 0.26, 0.94)
			else
				self.fogBackdrop.Visible = false
			end
		end
	end

	local showRespawn = respawnEndsAt ~= nil and phase ~= "WipeResetting" and phase ~= "Settling" and suppressRespawnOverlay ~= true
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
	self.fogRedIntensity = 0
	self.fogPulsePhase = 0
	self.lastAlertBannerY = nil
	ResetDawnBanner(self)
	ResetCityPopulation(self)
	if self.alertBanner then
		self.alertBanner.Visible = false
	end
	HidePersistentEvents(self)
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
	ResetTalismanModalState(self)
	for _, conn in self.talismanConns do
		conn:Disconnect()
	end
	table.clear(self.talismanConns)
	self.texts:Destroy()
end

return HorrorHudView
