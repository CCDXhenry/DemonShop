-- 团队结算纯规则单元测试（Lune）：覆盖生存天数、时长格式、4 人投票、离队动态分母、30 秒倒计时分流及单人直开
local SettlementRules = require("./SettlementRules")

-- 1. 生存天数与时间格式化
assert(SettlementRules.ComputeSurvivedDays(1) == 0, "Day 1 must report 0 survived days")
assert(SettlementRules.ComputeSurvivedDays(5) == 4, "Night 5 wipe must report 4 survived days")
assert(SettlementRules.ComputeSurvivedDays(8) == 7, "Day 8 dawn victory must report 7 survived days")

assert(SettlementRules.ComputeOutcomeSurvivedDays(7, "Victory", 7) == 7, "Day 7 soul victory must report 7 survived days")
assert(SettlementRules.ComputeOutcomeSurvivedDays(8, "Victory", 7) == 7, "Day 8 dawn victory must report 7 survived days")
assert(SettlementRules.ComputeOutcomeSurvivedDays(5, "Defeat", 7) == 4, "Night 5 defeat must keep 4 survived days")
assert(SettlementRules.ComputeOutcomeSurvivedDays(1, "Defeat", 7) == 0, "Day 1 defeat must keep 0 survived days")

assert(SettlementRules.FormatDuration(0) == "00:00", "0s format")
assert(SettlementRules.FormatDuration(18 * 60 + 42) == "18:42", "18:42 format")
assert(SettlementRules.FormatDuration(3599) == "59:59", "59:59 format")
assert(SettlementRules.FormatDuration(3665) == "1:01:05", "1:01:05 format")

-- 2. 四人局：队友区只展示三名队友（不含本人）；两人同意后 2/4，同一人重复同意不重复计数
local state4 = SettlementRules.CreateState(1, "Victory", 7, 1936, 1280, { 101, 102, 103, 104 })
local teammatesFor101 = SettlementRules.GetTeammatesForViewer(state4.memberUserIds, 101)
assert(#teammatesFor101 == 3, "4-player match must show 3 teammates for viewer")
assert(teammatesFor101[1] == 102 and teammatesFor101[2] == 103 and teammatesFor101[3] == 104, "Teammates order")

local r1 = SettlementRules.SetVote(state4, 101, true, 100, 30)
assert(r1.changed and not r1.startReset, "First agree starts countdown, no reset yet")
assert(state4.countdownEndsAt == 130, "Countdown must start at now + 30")
local r1Dup = SettlementRules.SetVote(state4, 101, true, 102, 30)
assert(not r1Dup.changed and SettlementRules.CountAgreed(state4) == 1, "Duplicate agree must not increment")

local r2 = SettlementRules.SetVote(state4, 102, true, 105, 30)
assert(r2.changed and not r2.startReset and SettlementRules.CountAgreed(state4) == 2, "2/4 agreed")
assert(state4.countdownEndsAt == 130, "Existing countdown must keep original deadline")

-- 3. 取消同意归零时停止倒计时
local c2 = SettlementRules.SetVote(state4, 102, false, 106, 30)
local c1 = SettlementRules.SetVote(state4, 101, false, 107, 30)
assert(c2.changed and c1.changed and SettlementRules.CountAgreed(state4) == 0, "Both cancelled")
assert(state4.countdownEndsAt == nil, "Countdown must clear when agreed count drops to 0")

-- 4. 两人同意 2/4 后，未同意者 104 离开 -> 2/3；最后一人 103 同意 -> 3/3 且只触发一次重置
SettlementRules.SetVote(state4, 101, true, 200, 30)
SettlementRules.SetVote(state4, 102, true, 201, 30)
local remUnagreed = SettlementRules.RemoveMember(state4, 104)
assert(remUnagreed.removed and not remUnagreed.allLeft and not remUnagreed.startReset, "Removing unagreed player updates denominator to 3")
assert(#state4.memberUserIds == 3 and SettlementRules.CountAgreed(state4) == 2, "2/3 remaining")

local finalAgree = SettlementRules.SetVote(state4, 103, true, 210, 30)
assert(finalAgree.changed and finalAgree.startReset and state4.stage == "Resetting", "3/3 triggers reset once")
local extraAgree = SettlementRules.SetVote(state4, 101, false, 211, 30)
assert(not extraAgree.changed, "Cannot change vote once Resetting")

-- 5. 未同意者留在场内到 30 秒倒计时结束 -> 超时分流：已同意者重开，未同意者返回大厅
local stateTimeout = SettlementRules.CreateState(2, "Defeat", 4, 1122, 320, { 201, 202, 203, 204 })
SettlementRules.SetVote(stateTimeout, 201, true, 1000, 30)
SettlementRules.SetVote(stateTimeout, 203, true, 1005, 30)
local notYet = SettlementRules.StepCountdown(stateTimeout, 1029.9)
assert(not notYet.timedOut, "Before 30s must not timeout")
local timedOut = SettlementRules.StepCountdown(stateTimeout, 1030.0)
assert(timedOut.timedOut, "At 30s must timeout")
assert(#timedOut.agreedUserIds == 2 and timedOut.agreedUserIds[1] == 201 and timedOut.agreedUserIds[2] == 203, "Agreed users kept for rematch")
assert(#timedOut.unagreedUserIds == 2 and timedOut.unagreedUserIds[1] == 202 and timedOut.unagreedUserIds[2] == 204, "Unagreed users kicked to lobby")
assert(stateTimeout.stage == "Resetting", "Timed out state enters Resetting")

-- 6. 已同意者外的最后一名未同意者离队 -> 自动触发全员同意重开
local stateLeaveWin = SettlementRules.CreateState(3, "Defeat", 1, 60, 5, { 301, 302 })
SettlementRules.SetVote(stateLeaveWin, 301, true, 100, 30)
local rem302 = SettlementRules.RemoveMember(stateLeaveWin, 302)
assert(rem302.removed and rem302.startReset and stateLeaveWin.stage == "Resetting", "Remaining solo agreed triggers reset")

-- 7. 单人局：仅本人时点击再次挑战直接重开；全员离开则返回 allLeft
local soloState = SettlementRules.CreateState(4, "Defeat", 0, 45, 0, { 401 })
assert(#SettlementRules.GetTeammatesForViewer(soloState.memberUserIds, 401) == 0, "Solo has 0 teammates")
local soloVote = SettlementRules.SetVote(soloState, 401, true, 500, 30)
assert(soloVote.changed and soloVote.startReset and soloState.stage == "Resetting", "Solo play again triggers immediate reset")

local emptyState = SettlementRules.CreateState(5, "Victory", 7, 100, 10, { 501 })
local allLeftRes = SettlementRules.RemoveMember(emptyState, 501)
assert(allLeftRes.removed and allLeftRes.allLeft, "Last player leaving marks allLeft")

print("PASS: SettlementRules checks")
