-- 地下室召唤阵客人轮换状态机与延迟入账队列
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)

local CustomerController = {}
local rng = Random.new()

export type PendingPayout = {
	count: number,
	baseValue: number,
	dueAt: number,
	warnIfBlocked: boolean,
	sellType: "Manual" | "Auto",
}

export type State = {
	phase: Types.CustomerPhase,
	templateName: string,
	serial: number,
	phaseStarted: number,
	phaseEnds: number,
	deck: { string },
	tradeSeq: number,
	pendingPayouts: { PendingPayout },
	lastVoiceByGroup: { [string]: number },
}

local function WalkDuration(): number
	local speed = math.max(0.1, Config.Customer.WalkSpeed)
	local dist = math.max(0.5, Config.Customer.WalkDistance)
	return dist / speed
end

local function ShuffleDeck(names: { string }, avoidName: string?): { string }
	local deck = table.clone(names)
	for i = #deck, 2, -1 do
		local j = rng:NextInteger(1, i)
		deck[i], deck[j] = deck[j], deck[i]
	end
	-- Pop 从末尾取出，避免新洗牌末尾与上一位客人重复
	if #deck > 1 and avoidName ~= nil and deck[#deck] == avoidName then
		deck[#deck], deck[1] = deck[1], deck[#deck]
	end
	return deck
end

local function PopNextCustomer(state: State): string
	if #state.deck == 0 then
		state.deck = ShuffleDeck(Config.Customer.TemplateNames, state.templateName)
	end
	local picked = table.remove(state.deck)
	return picked or Config.Customer.TemplateNames[1]
end

local function ApplyInitialPhase(state: State, now: number): ()
	local initialReady = Config.Customer.InitialReady
	state.phase = if initialReady then "Ready" else "Entering"
	state.phaseStarted = now
	state.phaseEnds = if initialReady then 0 else now + WalkDuration()
end

local function PickVoiceLine(state: State, templateName: string): (string?, string?, number?)
	local groupMap = Config.Customer.VoiceGroupByTemplate
	local linesMap = Config.Customer.VoiceLines
	if not groupMap or not linesMap then
		return nil, nil, nil
	end
	local groupKey = groupMap[templateName]
	if not groupKey then
		return nil, nil, nil
	end
	local lines = linesMap[groupKey]
	if not lines or #lines == 0 then
		return nil, nil, nil
	end
	local idx = 1
	if #lines > 1 then
		local prevIdx = state.lastVoiceByGroup[groupKey]
		idx = rng:NextInteger(1, #lines)
		if prevIdx ~= nil and idx == prevIdx then
			idx = (idx % #lines) + 1
		end
	end
	state.lastVoiceByGroup[groupKey] = idx
	local entry = lines[idx]
	return entry.soundName, entry.text, entry.duration
end

function CustomerController.New(now: number): State
	local state: State = {
		phase = "Ready",
		templateName = Config.Customer.TemplateNames[1],
		serial = 1,
		phaseStarted = now,
		phaseEnds = 0,
		deck = ShuffleDeck(Config.Customer.TemplateNames, nil),
		tradeSeq = 0,
		pendingPayouts = {},
		lastVoiceByGroup = {},
	}
	state.templateName = PopNextCustomer(state)
	ApplyInitialPhase(state, now)
	return state
end

function CustomerController.IsReady(state: State): boolean
	return state.phase == "Ready"
end

function CustomerController.Snapshot(state: State): Types.CustomerState
	return {
		phase = state.phase,
		templateName = state.templateName,
		serial = state.serial,
		phaseStarted = state.phaseStarted,
		phaseEnds = state.phaseEnds,
	}
end

function CustomerController.BeginTrade(
	state: State,
	now: number,
	submitterUserId: number?,
	fromPosition: Vector3,
	potionCount: number,
	baseValue: number,
	warnIfBlocked: boolean,
	qualities: { number }?
): Types.CustomerTrade?
	if state.phase ~= "Ready" or potionCount <= 0 then
		return nil
	end
	local voiceSoundName, voiceText, voiceDuration = PickVoiceLine(state, state.templateName)
	local baseLeave = math.max(0, Config.Customer.LeaveDelaySeconds)
	local leaveDelay = baseLeave
	if voiceDuration ~= nil and voiceDuration > 0 then
		local voiceDelay = math.max(0, Config.Customer.VoiceDelaySeconds or Config.Customer.CoinTossDelaySeconds or 0)
		local voicePad = math.max(0, Config.Customer.VoiceLeavePadSeconds or 0)
		leaveDelay = math.max(baseLeave, voiceDelay + voiceDuration + voicePad)
	end
	state.phase = "Trading"
	state.phaseStarted = now
	state.phaseEnds = now + leaveDelay
	state.serial += 1
	state.tradeSeq += 1
	table.insert(state.pendingPayouts, {
		count = potionCount,
		baseValue = baseValue,
		dueAt = now + math.max(0, Config.Customer.PayoutDelaySeconds),
		warnIfBlocked = warnIfBlocked,
		sellType = if submitterUserId ~= nil then "Manual" else "Auto",
	})
	return {
		tradeId = state.tradeSeq,
		templateName = state.templateName,
		submitterUserId = submitterUserId,
		fromPosition = fromPosition,
		potionCount = potionCount,
		qualities = qualities,
		started = now,
		voiceSoundName = voiceSoundName,
		voiceText = voiceText,
		voiceDuration = voiceDuration,
	}
end

function CustomerController.Step(state: State, now: number, payCallback: (baseValue: number, warnIfBlocked: boolean, sellType: "Manual" | "Auto") -> boolean): boolean
	for i = #state.pendingPayouts, 1, -1 do
		local entry = state.pendingPayouts[i]
		if now >= entry.dueAt then
			table.remove(state.pendingPayouts, i)
			payCallback(entry.baseValue, entry.warnIfBlocked, entry.sellType)
		end
	end

	local changed = false
	while true do
		if state.phase == "Trading" and now >= state.phaseEnds then
			state.phase = "Leaving"
			state.phaseStarted = state.phaseEnds
			state.phaseEnds = state.phaseStarted + WalkDuration()
			state.serial += 1
			changed = true
		elseif state.phase == "Leaving" and now >= state.phaseEnds then
			local minWait = math.max(0.1, Config.Customer.WaitMinSeconds)
			local maxWait = math.max(minWait, Config.Customer.WaitMaxSeconds)
			state.phase = "Waiting"
			state.phaseStarted = state.phaseEnds
			state.phaseEnds = state.phaseStarted + rng:NextNumber(minWait, maxWait)
			state.serial += 1
			changed = true
		elseif state.phase == "Waiting" and now >= state.phaseEnds then
			state.templateName = PopNextCustomer(state)
			state.phase = "Entering"
			state.phaseStarted = state.phaseEnds
			state.phaseEnds = state.phaseStarted + WalkDuration()
			state.serial += 1
			changed = true
		elseif state.phase == "Entering" and now >= state.phaseEnds then
			state.phase = "Ready"
			state.phaseStarted = state.phaseEnds
			state.phaseEnds = 0
			state.serial += 1
			changed = true
		else
			break
		end
	end
	return changed
end

function CustomerController.FlushPayouts(state: State, payCallback: (baseValue: number, warnIfBlocked: boolean, sellType: "Manual" | "Auto") -> boolean): ()
	if #state.pendingPayouts == 0 then
		return
	end
	local list = table.clone(state.pendingPayouts)
	table.clear(state.pendingPayouts)
	for _, entry in list do
		payCallback(entry.baseValue, entry.warnIfBlocked, entry.sellType)
	end
end

function CustomerController.ForceSwitch(state: State, now: number, targetIndex: number?): (string, number, number)
	local names = Config.Customer.TemplateNames
	local total = #names
	local nextIdx = 1
	if targetIndex ~= nil then
		nextIdx = math.clamp(math.floor(targetIndex), 1, total)
	else
		local currentIdx = table.find(names, state.templateName)
		nextIdx = if currentIdx then (currentIdx % total) + 1 else 1
	end
	state.templateName = names[nextIdx]
	state.phase = "Ready"
	state.phaseStarted = now
	state.phaseEnds = 0
	state.serial += 1
	return state.templateName, nextIdx, total
end

function CustomerController.Reset(state: State, now: number): ()
	table.clear(state.pendingPayouts)
	table.clear(state.lastVoiceByGroup)
	state.templateName = ""
	state.deck = ShuffleDeck(Config.Customer.TemplateNames, nil)
	state.templateName = PopNextCustomer(state)
	state.serial += 1
	ApplyInitialPhase(state, now)
end

return CustomerController
