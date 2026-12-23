-- 祭坛与自动熔炉 3D 进度条视图：本地 PlayerGui 克隆 AltarProgressBillboard 模板，驱动倒计时、数量角标与聚能脉冲
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))

local View = {}
View.__index = View

local TEMPLATE_NAME = "AltarProgressBillboard"
local MANUAL_OFFSET = Vector3.new(0, 4.5, 0)
local SMELTER_OFFSET = Vector3.new(0, 7.5, 0)
local AUTO_SMELTER_CLIMAX_SECONDS = 0.5
local PULSE_AMPLITUDE = 0.06
local PULSE_FREQUENCY = 14

local DEFAULT_NORMAL_START = Color3.fromRGB(108, 241, 255)
local DEFAULT_NORMAL_END = Color3.fromRGB(187, 93, 255)
local DEFAULT_CLIMAX_START = Color3.fromRGB(255, 28, 198)
local DEFAULT_CLIMAX_END = Color3.fromRGB(255, 214, 77)
local DEFAULT_NORMAL_STROKE = Color3.fromRGB(140, 196, 255)
local DEFAULT_CLIMAX_STROKE = Color3.fromRGB(255, 190, 96)

type Palette = {
	normalGradient: ColorSequence,
	climaxGradient: ColorSequence,
	normalStroke: Color3,
	climaxStroke: Color3,
}

type BarSlot = {
	gui: BillboardGui,
	adornee: Instance,
	rootScale: UIScale?,
	timeText: TextLabel?,
	countBadge: GuiObject?,
	countText: TextLabel?,
	fillFrame: Frame?,
	fillGradient: UIGradient?,
	barStroke: UIStroke?,
	lastTimeString: string,
	lastCount: number,
	isClimax: boolean,
}

export type View = typeof(setmetatable({} :: {
	manualSlot: BarSlot?,
	smelterSlot: BarSlot?,
	palette: Palette,
}, View))

local function ReadColorAttr(inst: Instance, attrName: string, fallback: Color3): Color3
	local raw = inst:GetAttribute(attrName)
	return if typeof(raw) == "Color3" then raw else fallback
end

local function BuildPalette(template: BillboardGui): Palette
	local normalStart = ReadColorAttr(template, "NormalStartColor", DEFAULT_NORMAL_START)
	local normalEnd = ReadColorAttr(template, "NormalEndColor", DEFAULT_NORMAL_END)
	local climaxStart = ReadColorAttr(template, "ClimaxStartColor", DEFAULT_CLIMAX_START)
	local climaxEnd = ReadColorAttr(template, "ClimaxEndColor", DEFAULT_CLIMAX_END)
	local normalStroke = ReadColorAttr(template, "NormalStrokeColor", DEFAULT_NORMAL_STROKE)
	local climaxStroke = ReadColorAttr(template, "ClimaxStrokeColor", DEFAULT_CLIMAX_STROKE)
	return {
		normalGradient = ColorSequence.new(normalStart, normalEnd),
		climaxGradient = ColorSequence.new(climaxStart, climaxEnd),
		normalStroke = normalStroke,
		climaxStroke = climaxStroke,
	}
end

local function CreateSlot(
	template: BillboardGui,
	playerGui: PlayerGui,
	name: string,
	adornee: Instance?,
	offset: Vector3,
	palette: Palette
): BarSlot?
	if not adornee then
		return nil
	end
	local gui = template:Clone()
	gui.Name = name
	gui.Enabled = false
	gui.Adornee = adornee
	gui.StudsOffsetWorldSpace = offset
	gui.Parent = playerGui

	local rootFrame = gui:FindFirstChild("RootFrame")
	local rootScaleInst = if rootFrame then rootFrame:FindFirstChild("RootScale") else nil
	local rootScale = if rootScaleInst and rootScaleInst:IsA("UIScale") then rootScaleInst else nil

	local timeInst = if rootFrame then rootFrame:FindFirstChild("TimeText") else nil
	local timeText = if timeInst and timeInst:IsA("TextLabel") then timeInst else nil

	local badgeInst = if rootFrame then rootFrame:FindFirstChild("CountBadge") else nil
	local countBadge = if badgeInst and badgeInst:IsA("GuiObject") then badgeInst else nil
	local countTextInst = if countBadge then countBadge:FindFirstChild("CountText") else nil
	local countText = if countTextInst and countTextInst:IsA("TextLabel") then countTextInst else nil

	local barBg = if rootFrame then rootFrame:FindFirstChild("BarBackground") else nil
	local barStrokeInst = if barBg then barBg:FindFirstChild("BarStroke") else nil
	local barStroke = if barStrokeInst and barStrokeInst:IsA("UIStroke") then barStrokeInst else nil

	local fillInst = if barBg then barBg:FindFirstChild("FillFrame") else nil
	local fillFrame = if fillInst and fillInst:IsA("Frame") then fillInst else nil
	local gradientInst = if fillFrame then fillFrame:FindFirstChild("FillGradient") else nil
	local fillGradient = if gradientInst and gradientInst:IsA("UIGradient") then gradientInst else nil

	if fillGradient then
		fillGradient.Color = palette.normalGradient
	end
	if barStroke then
		barStroke.Color = palette.normalStroke
	end

	return {
		gui = gui,
		adornee = adornee,
		rootScale = rootScale,
		timeText = timeText,
		countBadge = countBadge,
		countText = countText,
		fillFrame = fillFrame,
		fillGradient = fillGradient,
		barStroke = barStroke,
		lastTimeString = "",
		lastCount = -1,
		isClimax = false,
	}
end

local function HideSlot(slot: BarSlot, palette: Palette): ()
	if slot.gui.Enabled then
		slot.gui.Enabled = false
	end
	if slot.rootScale and slot.rootScale.Scale ~= 1 then
		slot.rootScale.Scale = 1
	end
	if slot.isClimax then
		slot.isClimax = false
		if slot.fillGradient then
			slot.fillGradient.Color = palette.normalGradient
		end
		if slot.barStroke then
			slot.barStroke.Color = palette.normalStroke
		end
	end
end

local function UpdateSlot(
	slot: BarSlot?,
	palette: Palette,
	endsAt: number?,
	duration: number,
	climaxSeconds: number,
	count: number,
	now: number,
	suppressed: boolean
): ()
	if not slot then
		return
	end
	if suppressed or not endsAt or slot.adornee.Parent == nil then
		HideSlot(slot, palette)
		return
	end
	local remaining = endsAt - now
	if remaining <= 0 then
		HideSlot(slot, palette)
		return
	end

	if slot.gui.Adornee ~= slot.adornee then
		slot.gui.Adornee = slot.adornee
	end
	if not slot.gui.Enabled then
		slot.gui.Enabled = true
	end

	local safeDuration = math.max(duration, 0.001)
	local progress = math.clamp(1 - remaining / safeDuration, 0, 1)
	if slot.fillFrame then
		slot.fillFrame.Size = UDim2.fromScale(progress, 1)
	end

	local timeString = string.format("%.1fs", remaining)
	if slot.timeText and timeString ~= slot.lastTimeString then
		slot.lastTimeString = timeString
		slot.timeText.Text = timeString
	end

	if slot.countBadge then
		local showBadge = count >= 2
		if slot.countBadge.Visible ~= showBadge then
			slot.countBadge.Visible = showBadge
		end
		if showBadge and slot.countText and count ~= slot.lastCount then
			slot.lastCount = count
			slot.countText.Text = string.format("×%d", count)
		elseif not showBadge then
			slot.lastCount = count
		end
	end

	local enteringClimax = remaining <= climaxSeconds
	if enteringClimax ~= slot.isClimax then
		slot.isClimax = enteringClimax
		if slot.fillGradient then
			slot.fillGradient.Color = if enteringClimax then palette.climaxGradient else palette.normalGradient
		end
		if slot.barStroke then
			slot.barStroke.Color = if enteringClimax then palette.climaxStroke else palette.normalStroke
		end
	end

	if slot.rootScale then
		if enteringClimax then
			slot.rootScale.Scale = 1 + PULSE_AMPLITUDE * math.sin(now * PULSE_FREQUENCY)
		elseif slot.rootScale.Scale ~= 1 then
			slot.rootScale.Scale = 1
		end
	end
end

function View.new(playerGui: PlayerGui, furnaceMouth: Attachment?, smelterCenter: BasePart?): View
	local uiFolder = ReplicatedStorage:FindFirstChild("UI")
	local templateInst = if uiFolder then uiFolder:FindFirstChild(TEMPLATE_NAME) else nil
	local template = if templateInst and templateInst:IsA("BillboardGui") then templateInst else nil

	if not template then
		warn("AltarProgressView: missing template ReplicatedStorage.UI." .. TEMPLATE_NAME)
		return setmetatable({
			manualSlot = nil,
			smelterSlot = nil,
			palette = {
				normalGradient = ColorSequence.new(DEFAULT_NORMAL_START, DEFAULT_NORMAL_END),
				climaxGradient = ColorSequence.new(DEFAULT_CLIMAX_START, DEFAULT_CLIMAX_END),
				normalStroke = DEFAULT_NORMAL_STROKE,
				climaxStroke = DEFAULT_CLIMAX_STROKE,
			},
		}, View)
	end

	local palette = BuildPalette(template)
	local manualSlot = CreateSlot(template, playerGui, "AltarProgress_Manual", furnaceMouth, MANUAL_OFFSET, palette)
	local smelterSlot = CreateSlot(template, playerGui, "AltarProgress_AutoSmelter", smelterCenter, SMELTER_OFFSET, palette)

	return setmetatable({
		manualSlot = manualSlot,
		smelterSlot = smelterSlot,
		palette = palette,
	}, View)
end

function View.UpdateManual(self: View, earliestEnds: number?, count: number, now: number, suppressed: boolean): ()
	local altarConfig = Config.Processing.Altar
	UpdateSlot(
		self.manualSlot,
		self.palette,
		earliestEnds,
		altarConfig.ConversionSeconds,
		altarConfig.ClimaxSeconds,
		count,
		now,
		suppressed
	)
end

function View.UpdateAutoSmelter(self: View, smelterEnds: number?, now: number, suppressed: boolean): ()
	UpdateSlot(
		self.smelterSlot,
		self.palette,
		smelterEnds,
		Config.Automation.Line.SmelterSeconds,
		AUTO_SMELTER_CLIMAX_SECONDS,
		0,
		now,
		suppressed
	)
end

function View.Destroy(self: View): ()
	if self.manualSlot then
		self.manualSlot.gui:Destroy()
		self.manualSlot = nil
	end
	if self.smelterSlot then
		self.smelterSlot.gui:Destroy()
		self.smelterSlot = nil
	end
end

return View
