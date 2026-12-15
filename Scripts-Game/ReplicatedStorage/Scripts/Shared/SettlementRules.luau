-- 团队结算纯规则集：生存天数口径、时长格式化、多人同意投票与 30 秒倒计时分流（无引擎依赖）
--!strict

local SettlementRules = {}

export type SettlementOutcome = "Victory" | "Defeat"
export type SettlementStage = "Waiting" | "Resetting"

export type SettlementState = {
	roundId: number,
	outcome: SettlementOutcome,
	stage: SettlementStage,
	survivedDays: number,
	durationSeconds: number,
	producedCount: number,
	memberUserIds: { number },
	agreedSet: { [number]: boolean },
	countdownEndsAt: number?,
}

export type VoteResult = {
	changed: boolean,
	startReset: boolean,
	agreedUserIds: { number }?,
}

export type RemoveResult = {
	removed: boolean,
	allLeft: boolean,
	startReset: boolean,
	agreedUserIds: { number }?,
}

export type CountdownResult = {
	timedOut: boolean,
	agreedUserIds: { number },
	unagreedUserIds: { number },
}

-- 生存天数按完整度过的夜晚计数（第 5 夜团灭显示 4 天，第 8 天黎明通关显示 7 天）
function SettlementRules.ComputeSurvivedDays(dayIndex: number): number
	return math.max(0, math.floor(dayIndex) - 1)
end

-- 结算展示天数：胜利统一至少展示完整生存目标天数（7 天），失败沿用完整度过的夜晚数
function SettlementRules.ComputeOutcomeSurvivedDays(
	dayIndex: number,
	outcome: SettlementOutcome,
	survivalDaysGoal: number?
): number
	local baseDays = SettlementRules.ComputeSurvivedDays(dayIndex)
	if outcome == "Victory" then
		local goal = math.max(1, math.floor(survivalDaysGoal or 7))
		return math.max(goal, baseDays)
	end
	return baseDays
end

-- 游戏时间显示分、秒（MM:SS），满一小时后增加小时位（H:MM:SS）
function SettlementRules.FormatDuration(elapsedSeconds: number): string
	local total = math.max(0, math.floor(elapsedSeconds))
	local hours = math.floor(total / 3600)
	local minutes = math.floor((total % 3600) / 60)
	local seconds = total % 60
	if hours > 0 then
		return string.format("%d:%02d:%02d", hours, minutes, seconds)
	end
	return string.format("%02d:%02d", minutes, seconds)
end

function SettlementRules.CreateState(
	roundId: number,
	outcome: SettlementOutcome,
	survivedDays: number,
	durationSeconds: number,
	producedCount: number,
	memberUserIds: { number }
): SettlementState
	local uniqueMembers: { number } = {}
	local seen: { [number]: boolean } = {}
	for _, userId in memberUserIds do
		if type(userId) == "number" and userId == userId and not seen[userId] then
			seen[userId] = true
			table.insert(uniqueMembers, userId)
		end
	end
	return {
		roundId = roundId,
		outcome = outcome,
		stage = "Waiting",
		survivedDays = math.max(0, math.floor(survivedDays)),
		durationSeconds = math.max(0, math.floor(durationSeconds)),
		producedCount = math.max(0, math.floor(producedCount)),
		memberUserIds = uniqueMembers,
		agreedSet = {},
		countdownEndsAt = nil,
	}
end

function SettlementRules.HasMember(state: SettlementState, userId: number): boolean
	for _, id in state.memberUserIds do
		if id == userId then
			return true
		end
	end
	return false
end

function SettlementRules.CountAgreed(state: SettlementState): number
	local count = 0
	for _, userId in state.memberUserIds do
		if state.agreedSet[userId] then
			count += 1
		end
	end
	return count
end

function SettlementRules.GetAgreedUserIds(state: SettlementState): { number }
	local result: { number } = {}
	for _, userId in state.memberUserIds do
		if state.agreedSet[userId] then
			table.insert(result, userId)
		end
	end
	return result
end

function SettlementRules.GetTeammatesForViewer(memberUserIds: { number }, viewerUserId: number): { number }
	local result: { number } = {}
	for _, userId in memberUserIds do
		if userId ~= viewerUserId then
			table.insert(result, userId)
		end
	end
	return result
end

function SettlementRules.SetVote(
	state: SettlementState,
	userId: number,
	agree: boolean,
	now: number,
	countdownSeconds: number
): VoteResult
	if state.stage ~= "Waiting" or not SettlementRules.HasMember(state, userId) then
		return { changed = false, startReset = false }
	end

	-- 单人局仅剩本人时，点击「再次挑战」直接触发单人重开
	if #state.memberUserIds == 1 then
		if agree then
			state.agreedSet[userId] = true
			state.stage = "Resetting"
			state.countdownEndsAt = nil
			return {
				changed = true,
				startReset = true,
				agreedUserIds = { userId },
			}
		end
		return { changed = false, startReset = false }
	end

	local prev = state.agreedSet[userId] == true
	if prev == agree then
		return { changed = false, startReset = false }
	end

	state.agreedSet[userId] = (if agree then true else nil) :: any
	local agreedCount = SettlementRules.CountAgreed(state)
	if agreedCount <= 0 then
		state.countdownEndsAt = nil
	elseif agreedCount >= #state.memberUserIds then
		state.stage = "Resetting"
		state.countdownEndsAt = nil
		return {
			changed = true,
			startReset = true,
			agreedUserIds = table.clone(state.memberUserIds),
		}
	elseif state.countdownEndsAt == nil then
		state.countdownEndsAt = now + math.max(1, countdownSeconds)
	end

	return {
		changed = true,
		startReset = false,
	}
end

function SettlementRules.RemoveMember(state: SettlementState, userId: number): RemoveResult
	local removedIndex: number? = nil
	for idx, id in state.memberUserIds do
		if id == userId then
			removedIndex = idx
			break
		end
	end
	if not removedIndex then
		return {
			removed = false,
			allLeft = #state.memberUserIds == 0,
			startReset = false,
		}
	end

	table.remove(state.memberUserIds, removedIndex)
	state.agreedSet[userId] = nil

	if #state.memberUserIds == 0 then
		state.countdownEndsAt = nil
		return {
			removed = true,
			allLeft = true,
			startReset = false,
		}
	end

	if state.stage == "Waiting" then
		local agreedCount = SettlementRules.CountAgreed(state)
		if agreedCount <= 0 then
			state.countdownEndsAt = nil
		elseif agreedCount >= #state.memberUserIds then
			state.stage = "Resetting"
			state.countdownEndsAt = nil
			return {
				removed = true,
				allLeft = false,
				startReset = true,
				agreedUserIds = table.clone(state.memberUserIds),
			}
		end
	end

	return {
		removed = true,
		allLeft = false,
		startReset = false,
	}
end

function SettlementRules.StepCountdown(state: SettlementState, now: number): CountdownResult
	if state.stage ~= "Waiting" or state.countdownEndsAt == nil or now < state.countdownEndsAt then
		return {
			timedOut = false,
			agreedUserIds = {},
			unagreedUserIds = {},
		}
	end

	local agreedUserIds: { number } = {}
	local unagreedUserIds: { number } = {}
	for _, userId in state.memberUserIds do
		if state.agreedSet[userId] then
			table.insert(agreedUserIds, userId)
		else
			table.insert(unagreedUserIds, userId)
		end
	end

	state.stage = "Resetting"
	state.countdownEndsAt = nil
	state.memberUserIds = agreedUserIds

	return {
		timedOut = true,
		agreedUserIds = agreedUserIds,
		unagreedUserIds = unagreedUserIds,
	}
end

return SettlementRules
