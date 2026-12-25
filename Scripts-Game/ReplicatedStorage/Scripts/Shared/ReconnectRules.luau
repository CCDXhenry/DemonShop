-- 断线重连纯规则集：TTL 过期判定、紧凑品质数组与快照校验、黎明阻塞缓冲回退及提前离场天数换算（无引擎服务依赖）
--!strict
local Config = require(script.Parent.GameConfig)

export type MatchReconnectRecord = {
	d: number, -- 当前天数（正整数）
	ph: "Day" | "Night", -- 当前昼夜阶段（DawnBlocked 落盘/重建时回退为 "Night"）
	rem: number, -- 当前阶段剩余秒数（非负整数）
	f: { number }, -- 已解锁设施 ID 紧凑数组
	b: { { number } }, -- 打手 1/2 升级等级紧凑数组（按 BruteUpgradeOrder 顺序）
	p: number, -- 累计产出（roundProducedSoulStones，统计口径）
	mp: { number }, -- 手动存放池 Pool 按品质计数 [普通, 金色, 钻石]
	ac: { number }, -- 自动进料池 Chute 按品质计数 [普通, 金色, 钻石]
	ap: { number }, -- 自动已画符输出池 AutoPainted 按品质计数 [普通, 金色, 钻石]
	ms: { number }, -- 手动区货架药水 shelfCounts 按品质计数 [普通, 金色, 钻石]
	as: { number }, -- 自动区货架药水 autoShelfCounts 按品质计数 [普通, 金色, 钻石]
	expiresAt: number, -- 公共表逻辑过期 Unix 时间戳（秒）
}

local ReconnectRules = {}

local function Finite(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function NonNegInt(value: unknown, maxVal: number?): boolean
	if not Finite(value) then
		return false
	end
	local num = value :: number
	if num < 0 or num % 1 ~= 0 then
		return false
	end
	if maxVal ~= nil and num > maxVal then
		return false
	end
	return true
end

local function PositiveInt(value: unknown, maxVal: number?): boolean
	return NonNegInt(value, maxVal) and (value :: number) >= 1
end

local function NonEmptyBoundedString(value: unknown, maxLen: number): boolean
	return type(value) == "string" and #value >= 1 and #value <= maxLen
end

function ReconnectRules.IsExpired(expiresAt: number, now: number): boolean
	if not Finite(expiresAt) or not Finite(now) then
		return true
	end
	return now >= expiresAt
end

function ReconnectRules.ValidateQualityCounts(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local bucketCount = Config.Reconnect.QualityBucketCount
	local maxCount = Config.Reconnect.MaxQualityCount
	local tbl = value :: { [unknown]: unknown }
	local count = 0
	for k, v in tbl do
		if not NonNegInt(k, bucketCount) or (k :: number) < 1 then
			return false
		end
		if not NonNegInt(v, maxCount) then
			return false
		end
		count += 1
	end
	return count == bucketCount
end

function ReconnectRules.CopyQualityCounts(counts: { number }?): { number }
	local bucketCount = Config.Reconnect.QualityBucketCount
	local result = table.create(bucketCount, 0)
	if counts then
		for i = 1, bucketCount do
			local raw = counts[i]
			if type(raw) == "number" and raw == raw and raw >= 0 and raw % 1 == 0 then
				result[i] = math.min(raw, Config.Reconnect.MaxQualityCount)
			end
		end
	end
	return result
end

function ReconnectRules.EqualQualityCounts(a: { number }?, b: { number }?): boolean
	local bucketCount = Config.Reconnect.QualityBucketCount
	local left = ReconnectRules.CopyQualityCounts(a)
	local right = ReconnectRules.CopyQualityCounts(b)
	for i = 1, bucketCount do
		if left[i] ~= right[i] then
			return false
		end
	end
	return true
end

local function ValidateLevelsMap(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local count = 0
	for k, v in value :: { [unknown]: unknown } do
		if not NonEmptyBoundedString(k, 32) then
			return false
		end
		if not NonNegInt(v, Config.Reconnect.MaxLevelValue) then
			return false
		end
		count += 1
		if count > Config.Reconnect.MaxLevelEntries then
			return false
		end
	end
	return true
end

local function EqualLevelsMap(a: { [string]: number }, b: { [string]: number }): boolean
	for k, va in a do
		if b[k] ~= va then
			return false
		end
	end
	for k, vb in b do
		if a[k] ~= vb then
			return false
		end
	end
	return true
end

function ReconnectRules.ValidateReconnectSaveData(value: unknown): (boolean, string?)
	if type(value) ~= "table" then
		return false, "invalidReconnectType"
	end
	local d = value :: { [string]: unknown }
	local cfg = Config.Reconnect
	if not NonEmptyBoundedString(d.matchId, cfg.MaxIdLength) then
		return false, "invalidMatchId"
	end
	if not NonEmptyBoundedString(d.roundId, cfg.MaxIdLength) then
		return false, "invalidRoundId"
	end
	if not NonEmptyBoundedString(d.accessCode, cfg.MaxAccessCodeLength) then
		return false, "invalidAccessCode"
	end
	if not NonNegInt(d.expiresAt) then
		return false, "invalidExpiresAt"
	end
	if not NonNegInt(d.coins, Config.Player.Economy.MaximumCoins) then
		return false, "invalidReconnectCoins"
	end
	if not ValidateLevelsMap(d.levels) then
		return false, "invalidReconnectLevels"
	end
	if type(d.starterCoinsGranted) ~= "boolean" or type(d.upgradeStarterCoinsGranted) ~= "boolean" then
		return false, "invalidReconnectFlags"
	end
	if not PositiveInt(d.leftDayIndex, 10000) then
		return false, "invalidLeftDayIndex"
	end
	if type(d.pendingTalismanOnLeave) ~= "boolean" then
		return false, "invalidPendingTalisman"
	end
	if not ReconnectRules.ValidateQualityCounts(d.potions) then
		return false, "invalidReconnectPotions"
	end
	return true, nil
end

function ReconnectRules.CopyReconnectSaveData(data: Config.ReconnectSaveData?): Config.ReconnectSaveData?
	if data == nil then
		return nil
	end
	return {
		matchId = data.matchId,
		roundId = data.roundId,
		accessCode = data.accessCode,
		expiresAt = data.expiresAt,
		coins = data.coins,
		levels = table.clone(data.levels),
		starterCoinsGranted = data.starterCoinsGranted == true,
		upgradeStarterCoinsGranted = data.upgradeStarterCoinsGranted == true,
		leftDayIndex = data.leftDayIndex,
		pendingTalismanOnLeave = data.pendingTalismanOnLeave == true,
		potions = ReconnectRules.CopyQualityCounts(data.potions),
	}
end

function ReconnectRules.EqualReconnectSaveData(a: Config.ReconnectSaveData?, b: Config.ReconnectSaveData?): boolean
	if a == nil and b == nil then
		return true
	end
	if a == nil or b == nil then
		return false
	end
	return a.matchId == b.matchId
		and a.roundId == b.roundId
		and a.accessCode == b.accessCode
		and a.expiresAt == b.expiresAt
		and a.coins == b.coins
		and (a.starterCoinsGranted == true) == (b.starterCoinsGranted == true)
		and (a.upgradeStarterCoinsGranted == true) == (b.upgradeStarterCoinsGranted == true)
		and a.leftDayIndex == b.leftDayIndex
		and (a.pendingTalismanOnLeave == true) == (b.pendingTalismanOnLeave == true)
		and EqualLevelsMap(a.levels, b.levels)
		and ReconnectRules.EqualQualityCounts(a.potions, b.potions)
end

local function ValidateFacilityList(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local list = value :: { [unknown]: unknown }
	local seen: { [number]: boolean } = {}
	local count = 0
	for k, v in list do
		if not PositiveInt(k, 64) or not PositiveInt(v, 1000) or seen[v :: number] then
			return false
		end
		seen[v :: number] = true
		count += 1
	end
	return count == #list
end

local function ValidateBruteLevels(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local list = value :: { [unknown]: unknown }
	local count = 0
	for k, entry in list do
		if not PositiveInt(k, 8) or type(entry) ~= "table" then
			return false
		end
		local inner = entry :: { [unknown]: unknown }
		local innerCount = 0
		for ik, iv in inner do
			if not PositiveInt(ik, 16) or not NonNegInt(iv, Config.Reconnect.MaxLevelValue) then
				return false
			end
			innerCount += 1
		end
		if innerCount ~= #inner then
			return false
		end
		count += 1
	end
	return count == #list
end

function ReconnectRules.ValidateMatchRecord(value: unknown): (boolean, string?)
	if type(value) ~= "table" then
		return false, "invalidRecordType"
	end
	local r = value :: { [string]: unknown }
	if not PositiveInt(r.d, 10000) then
		return false, "invalidDay"
	end
	if r.ph ~= "Day" and r.ph ~= "Night" then
		return false, "invalidPhase"
	end
	if not NonNegInt(r.rem, 86400) then
		return false, "invalidRemaining"
	end
	if not ValidateFacilityList(r.f) then
		return false, "invalidFacilities"
	end
	if not ValidateBruteLevels(r.b) then
		return false, "invalidBruteLevels"
	end
	if not NonNegInt(r.p, Config.Player.Economy.MaximumCoins) then
		return false, "invalidProduced"
	end
	if
		not ReconnectRules.ValidateQualityCounts(r.mp)
		or not ReconnectRules.ValidateQualityCounts(r.ac)
		or not ReconnectRules.ValidateQualityCounts(r.ap)
		or not ReconnectRules.ValidateQualityCounts(r.ms)
		or not ReconnectRules.ValidateQualityCounts(r.as)
	then
		return false, "invalidPoolCounts"
	end
	if not NonNegInt(r.expiresAt) then
		return false, "invalidRecordExpiresAt"
	end
	return true, nil
end

function ReconnectRules.ResolveRebuildClock(phase: string, remainingSeconds: number): ("Day" | "Night", number)
	local buffer = math.max(1, math.floor(Config.Reconnect.DawnBlockedRebuildBufferSeconds))
	if phase == "DawnBlocked" or (phase ~= "Day" and phase ~= "Night") then
		return "Night", buffer
	end
	if not Finite(remainingSeconds) or remainingSeconds <= 0 then
		return "Night", buffer
	end
	return phase :: ("Day" | "Night"), math.max(1, math.floor(remainingSeconds))
end

function ReconnectRules.ShouldForcePersonalDefeatOnReconnect(data: Config.ReconnectSaveData?): boolean
	return data ~= nil and data.pendingTalismanOnLeave == true
end

-- 与游戏服 SettlementRules.ComputeSurvivedDays 保持完全一致（按完整度过的夜晚数计）
function ReconnectRules.ComputeSurvivedNightsForEarlyLeave(leftDayIndex: number): number
	if not Finite(leftDayIndex) then
		return 0
	end
	return math.max(0, math.floor(leftDayIndex) - 1)
end

function ReconnectRules.FormatCountdown(remainingSeconds: number): string
	local total = if Finite(remainingSeconds) then math.max(0, math.ceil(remainingSeconds)) else 0
	local minutes = math.floor(total / 60)
	local seconds = total % 60
	return string.format("%d:%02d", minutes, seconds)
end

return ReconnectRules
