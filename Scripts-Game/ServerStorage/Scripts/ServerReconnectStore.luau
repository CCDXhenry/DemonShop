-- 断线重连房间公共表存储封装：基于 MatchReconnectStore DataStore 实现无缓存实时读取、6s 节流合并写入与结算删除
--!strict
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ReconnectRules = require(Shared.ReconnectRules)
local DataStoreTool = require(ServerStorage.Core.Scripts.DataStoreTool)

local ServerReconnectStore = {}

local cachedStore: GlobalDataStore? = nil
local lastWriteAt: { [string]: number } = {}
local pendingRecords: { [string]: ReconnectRules.MatchReconnectRecord } = {}
local flushScheduled: { [string]: boolean } = {}
local writeGenerations: { [string]: number } = {}

local function GetStore(): GlobalDataStore
	if cachedStore == nil then
		cachedStore = DataStoreService:GetDataStore(Config.Reconnect.StoreName)
	end
	return cachedStore :: GlobalDataStore
end

local function CopyMatchRecord(record: ReconnectRules.MatchReconnectRecord): ReconnectRules.MatchReconnectRecord
	local bruteCopy: { { number } } = {}
	for i, entry in record.b do
		bruteCopy[i] = table.clone(entry)
	end
	return {
		d = record.d,
		ph = record.ph,
		rem = record.rem,
		f = table.clone(record.f),
		b = bruteCopy,
		p = record.p,
		mp = ReconnectRules.CopyQualityCounts(record.mp),
		ac = ReconnectRules.CopyQualityCounts(record.ac),
		ap = ReconnectRules.CopyQualityCounts(record.ap),
		ms = ReconnectRules.CopyQualityCounts(record.ms),
		as = ReconnectRules.CopyQualityCounts(record.as),
		expiresAt = record.expiresAt,
	}
end

function ServerReconnectStore.CreateInitialMatchRecord(now: number?, bruteUpgradeCount: number?): ReconnectRules.MatchReconnectRecord
	local timestamp = math.floor(now or os.time())
	local bruteCount = 2
	local upgradeCount = if bruteUpgradeCount and bruteUpgradeCount >= 1 then math.floor(bruteUpgradeCount) else 2
	local initialBrutes: { { number } } = {}
	for i = 1, bruteCount do
		initialBrutes[i] = table.create(upgradeCount, 0)
	end
	return {
		d = 1,
		ph = "Day",
		rem = math.max(1, math.floor(Config.Horror.Cycle.DayDuration)),
		f = {},
		b = initialBrutes,
		p = 0,
		mp = table.create(Config.Reconnect.QualityBucketCount, 0),
		ac = table.create(Config.Reconnect.QualityBucketCount, 0),
		ap = table.create(Config.Reconnect.QualityBucketCount, 0),
		ms = table.create(Config.Reconnect.QualityBucketCount, 0),
		as = table.create(Config.Reconnect.QualityBucketCount, 0),
		expiresAt = timestamp + Config.Reconnect.ActiveRoomTtlSeconds,
	}
end

function ServerReconnectStore.GetMatch(matchId: string): (boolean, ReconnectRules.MatchReconnectRecord?, string?)
	if type(matchId) ~= "string" or #matchId == 0 or #matchId > Config.Reconnect.MaxIdLength then
		return false, nil, "invalidMatchId"
	end
	local getOptions = Instance.new("DataStoreGetOptions")
	getOptions.UseCache = false
	local ok, raw = DataStoreTool.SafeGet(GetStore(), matchId, getOptions)
	getOptions:Destroy()
	if not ok then
		return false, nil, "storageFailure"
	end
	if raw == nil then
		return true, nil, nil
	end
	local valid, invalidReason = ReconnectRules.ValidateMatchRecord(raw)
	if not valid then
		warn("[ServerReconnectStore] Invalid match record for", matchId, invalidReason)
		return true, nil, invalidReason
	end
	return true, CopyMatchRecord(raw :: ReconnectRules.MatchReconnectRecord), nil
end

local function WriteImmediate(matchId: string, record: ReconnectRules.MatchReconnectRecord, expectedGen: number?): (boolean, string?)
	local ok, err = DataStoreTool.SafeSet(GetStore(), matchId, record, true)
	if ok then
		lastWriteAt[matchId] = os.clock()
		return true, nil
	end
	if expectedGen == nil or writeGenerations[matchId] == expectedGen then
		warn("[ServerReconnectStore] Failed to upsert match record:", matchId, err)
	end
	return false, "storageFailure"
end

function ServerReconnectStore.UpsertMatch(
	matchId: string,
	record: ReconnectRules.MatchReconnectRecord,
	forceImmediate: boolean?
): (boolean, string?)
	if type(matchId) ~= "string" or #matchId == 0 or #matchId > Config.Reconnect.MaxIdLength then
		return false, "invalidMatchId"
	end
	local valid, invalidReason = ReconnectRules.ValidateMatchRecord(record)
	if not valid then
		warn("[ServerReconnectStore] Refusing invalid upsert record:", matchId, invalidReason)
		return false, invalidReason
	end
	local copy = CopyMatchRecord(record)
	local gen = (writeGenerations[matchId] or 0) + 1
	writeGenerations[matchId] = gen

	if forceImmediate == true then
		pendingRecords[matchId] = nil
		flushScheduled[matchId] = nil
		return WriteImmediate(matchId, copy, gen)
	end

	local minInterval = Config.Reconnect.MinWriteIntervalSeconds
	local lastAt = lastWriteAt[matchId]
	local elapsed = if lastAt then os.clock() - lastAt else minInterval
	if elapsed >= minInterval then
		pendingRecords[matchId] = nil
		flushScheduled[matchId] = nil
		return WriteImmediate(matchId, copy, gen)
	end

	pendingRecords[matchId] = copy
	if not flushScheduled[matchId] then
		flushScheduled[matchId] = true
		local waitSeconds = math.max(0.1, minInterval - elapsed)
		task.delay(waitSeconds, function(): ()
			flushScheduled[matchId] = nil
			local pending = pendingRecords[matchId]
			if not pending then
				return
			end
			pendingRecords[matchId] = nil
			WriteImmediate(matchId, pending, writeGenerations[matchId])
		end)
	end
	return true, "throttled"
end

function ServerReconnectStore.RemoveMatch(matchId: string): (boolean, string?)
	if type(matchId) ~= "string" or #matchId == 0 or #matchId > Config.Reconnect.MaxIdLength then
		return false, "invalidMatchId"
	end
	writeGenerations[matchId] = (writeGenerations[matchId] or 0) + 1
	pendingRecords[matchId] = nil
	flushScheduled[matchId] = nil
	local ok, err = DataStoreTool.SafeRemove(GetStore(), matchId)
	if not ok then
		warn("[ServerReconnectStore] Failed to remove match record:", matchId, err)
		return false, "storageFailure"
	end
	return true, nil
end

return ServerReconnectStore
