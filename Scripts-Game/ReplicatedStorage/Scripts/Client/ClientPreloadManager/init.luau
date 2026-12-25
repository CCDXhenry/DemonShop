-- 客户端业务资产预加载与预热调度器：读取声明式清单并串联 AssetPreloader 与 AssetWarmup 生命周期。
--!strict
local Players = game:GetService("Players")

local AssetPreloader = require(script.AssetPreloader)
local AssetWarmup = require(script.AssetWarmup)
local Manifest = require(script.ClientPreloadManifest)

local Manager = {}

type UnitWarmupKind = Manifest.UnitWarmupKind
export type TierStats = {
	collected: number,
	downloaded: number,
	failed: number,
	warmups: number,
	warmed: number,
	warmupFailed: number,
}
type Session = {
	preloader: AssetPreloader.Preloader,
	warmup: AssetWarmup.Warmup,
	unitWarmups: { [Instance]: UnitWarmupKind },
	connections: { RBXScriptConnection },
	toolConnection: RBXScriptConnection?,
}

local WarmupUriKinds: { [AssetPreloader.AssetKind]: boolean } = {
	Image = true,
	Decal = true,
	Animation = true,
	Sound = true,
	Video = true,
}

local CRITICAL_DOWNLOAD_WEIGHT = 0.85
local CRITICAL_UI_WARMUP_WEIGHT = 0.15
local CRITICAL_UI_WARMUP_TIMEOUT = 2.0
local MAX_LOGGED_TIMEOUT_URIS = 5
local LOG_PREFIX = "[ClientPreloadManager]"

local session: Session? = nil
local earlyPromotions: { [string]: boolean } = {}

local function GroupsToList(groups: { [string]: boolean }): { string }
	local list: { string } = {}
	for group in groups do
		table.insert(list, group)
	end
	return list
end

local function RegisterBusinessAssets(run: Session): ()
	local preloader = run.preloader
	local bundle = Manifest.Collect()
	for _, entry in bundle.trees do
		if entry.warmupKind then
			run.unitWarmups[entry.root] = entry.warmupKind
		end
		preloader:AddTree(entry.root, {
			priority = entry.priority,
			groups = entry.groups,
			filter = entry.filter,
		})
	end
	for _, entry in bundle.uris do
		preloader:AddUri(entry.uri, entry.kind, {
			priority = entry.priority,
			groups = entry.groups,
			sourcePath = entry.sourcePath,
		})
	end
end

local function BindEquipment(run: Session): ()
	local player = Players.LocalPlayer
	if not player then
		return
	end
	local function OnChildAdded(child: Instance)
		if session == run and child:IsA("Tool") then
			Manager.Promote(Manifest.Groups.EquipmentPrefix .. child.Name)
		end
	end
	local function OnCharacterAdded(character: Model)
		if run.toolConnection then
			run.toolConnection:Disconnect()
		end
		run.toolConnection = character.ChildAdded:Connect(OnChildAdded)
		for _, child in character:GetChildren() do
			OnChildAdded(child)
		end
	end
	table.insert(run.connections, player.CharacterAdded:Connect(OnCharacterAdded))
	if player.Character then
		OnCharacterAdded(player.Character)
	end
end

function Manager.PreloadAsync(targets: { Instance | string }, onAssetFetched: ((string, Enum.AssetFetchStatus) -> ())?): boolean
	return AssetPreloader.PreloadAsync(targets, onAssetFetched)
end

function Manager.Promote(group: string): ()
	if session then
		session.preloader:Promote(group)
		session.warmup:Promote(group)
	elseif group ~= "" then
		earlyPromotions[group] = true
	end
end

function Manager.GetStats(): { TierStats }
	local snapshot: { TierStats } = {}
	local run = session
	if not run then
		return snapshot
	end
	local progress = run.preloader:GetProgress()
	local warmupStats = run.warmup:GetStats()
	for index = 1, 3 do
		local dl = progress.byPriority[index]
		local wm = warmupStats.byPriority[index]
		snapshot[index] = {
			collected = if dl then dl.total else 0,
			downloaded = if dl then dl.succeeded else 0,
			failed = if dl then dl.failed else 0,
			warmups = if wm then wm.queued else 0,
			warmed = if wm then wm.warmed else 0,
			warmupFailed = if wm then wm.failed else 0,
		}
	end
	return snapshot
end

function Manager.GetDownloadDiagnostic(uri: string): AssetPreloader.DownloadDiagnostic?
	local run = session
	return if run then run.preloader:GetDownloadDiagnostic(uri) else nil
end

function Manager.Cancel(): ()
	local run = session
	session = nil
	table.clear(earlyPromotions)
	if not run then
		return
	end
	local player = Players.LocalPlayer
	if player then
		player:SetAttribute("PreloadCriticalProgress", nil)
		player:SetAttribute("PreloadCriticalDone", nil)
	end
	if run.toolConnection then
		run.toolConnection:Disconnect()
		run.toolConnection = nil
	end
	for _, connection in run.connections do
		connection:Disconnect()
	end
	table.clear(run.connections)
	run.preloader:Cancel()
	run.warmup:Cancel()
end

function Manager.PrepareGame(): ()
	if session then
		Manager.Cancel()
	end
	local player = Players.LocalPlayer
	if player then
		player:SetAttribute("PreloadCriticalDone", false)
		player:SetAttribute("PreloadCriticalProgress", 0)
	end
	local startedAt = os.clock()
	local criticalDownloadFinishedAt: number? = nil
	local criticalDownloadsDone = false
	local criticalDone = false
	local criticalTimeoutScheduled = false
	local unitWarmups: { [Instance]: UnitWarmupKind } = {}
	local run: Session
	local warmup: AssetWarmup.Warmup
	local preloader: AssetPreloader.Preloader

	local function FinishCritical(timedOut: boolean): ()
		if criticalDone or session ~= run then
			return
		end
		criticalDone = true
		if player then
			player:SetAttribute("PreloadCriticalProgress", 1)
			player:SetAttribute("PreloadCriticalDone", true)
		end
		local finishedAt = os.clock()
		local dlElapsed = (criticalDownloadFinishedAt or finishedAt) - startedAt
		local uiElapsed = finishedAt - (criticalDownloadFinishedAt or finishedAt)
		local uiStats = warmup:GetPriorityKindStats(1, "Image")
		local diag = warmup:GetImageDiagnostics()
		local timeoutSuffix = ""
		if #diag.timedOutUris > 0 then
			local sampleCount = math.min(#diag.timedOutUris, MAX_LOGGED_TIMEOUT_URIS)
			local samples = table.create(sampleCount)
			for index = 1, sampleCount do
				samples[index] = diag.timedOutUris[index]
			end
			timeoutSuffix = string.format(" | 超时样例: %s", table.concat(samples, ", "))
		end
		print(
			string.format(
				"%s P1 放行 | 下载=%.2fs UI预热=%.2fs 超时兜底=%s | P1Image=%d/%d 保活=%d/%d IsLoaded超时=%d%s",
				LOG_PREFIX,
				dlElapsed,
				uiElapsed,
				tostring(timedOut),
				uiStats.warmed + uiStats.failed,
				uiStats.queued,
				diag.pinnedCount,
				diag.maxPinnedImages,
				#diag.timedOutUris,
				timeoutSuffix
			)
		)
	end

	local function UpdateCriticalReadiness(snapshot: AssetPreloader.ProgressSnapshot?): ()
		if criticalDone or session ~= run then
			return
		end
		local current = snapshot or preloader:GetProgress()
		local critical = current.byPriority[1]
		local dlRatio = if critical and critical.total > 0 then critical.completed / critical.total else 1
		if not criticalDownloadsDone and dlRatio >= 1 then
			criticalDownloadsDone = true
			criticalDownloadFinishedAt = os.clock()
		end
		if not criticalDownloadsDone then
			if player then
				player:SetAttribute("PreloadCriticalProgress", math.clamp(dlRatio * CRITICAL_DOWNLOAD_WEIGHT, 0, CRITICAL_DOWNLOAD_WEIGHT))
			end
			return
		end
		local uiStats = warmup:GetPriorityKindStats(1, "Image")
		local uiDone = uiStats.warmed + uiStats.failed
		if uiStats.queued == 0 or uiDone >= uiStats.queued then
			FinishCritical(false)
			return
		end
		if player then
			local uiRatio = math.clamp(uiDone / uiStats.queued, 0, 1)
			player:SetAttribute("PreloadCriticalProgress", CRITICAL_DOWNLOAD_WEIGHT + CRITICAL_UI_WARMUP_WEIGHT * uiRatio)
		end
		if not criticalTimeoutScheduled then
			criticalTimeoutScheduled = true
			task.delay(CRITICAL_UI_WARMUP_TIMEOUT, function()
				if session == run and not criticalDone then
					FinishCritical(true)
				end
			end)
		end
	end

	warmup = AssetWarmup.new({
		onTaskDone = function(_key: string | Instance, kind: string, _success: boolean)
			if kind == "Image" and criticalDownloadsDone and not criticalDone then
				UpdateCriticalReadiness(nil)
			end
		end,
	})

	preloader = AssetPreloader.new({
		onProgress = function(snapshot: AssetPreloader.ProgressSnapshot)
			UpdateCriticalReadiness(snapshot)
		end,
		onUriReady = function(uri: string, kind: AssetPreloader.AssetKind, success: boolean, groups: { [string]: boolean }, priority: number)
			if not success or not WarmupUriKinds[kind] then
				return
			end
			warmup:Enqueue({
				key = kind .. ":" .. uri,
				kind = kind,
				uri = uri,
				priority = priority,
				groups = GroupsToList(groups),
			})
		end,
		onUnitReady = function(_unitId: string, root: Instance?, _allSucceeded: boolean, groups: { [string]: boolean }, priority: number)
			if not root then
				return
			end
			local warmupKind = unitWarmups[root]
			if not warmupKind then
				return
			end
			warmup:Enqueue({
				key = root,
				kind = warmupKind,
				source = root,
				priority = priority,
				groups = GroupsToList(groups),
			})
		end,
	})

	for group in earlyPromotions do
		preloader:Promote(group)
		warmup:Promote(group)
	end
	table.clear(earlyPromotions)

	run = {
		preloader = preloader,
		warmup = warmup,
		unitWarmups = unitWarmups,
		connections = {},
		toolConnection = nil,
	}
	session = run

	RegisterBusinessAssets(run)
	-- 注册结束后才计算分母；没有 P1 下载时直接进入 UI 预热或完成阶段。
	UpdateCriticalReadiness(preloader:GetProgress())
	BindEquipment(run)
	warmup:Start()
	preloader:Start()

	if not preloader:WaitForIdle() or session ~= run then
		return
	end
	if not warmup:WaitForIdle() or session ~= run then
		return
	end
	local diag = warmup:GetImageDiagnostics()
	print(
		string.format(
			"%s 后台预热完成 | 总耗时=%.2fs 保活=%d/%d IsLoaded超时=%d",
			LOG_PREFIX,
			os.clock() - startedAt,
			diag.pinnedCount,
			diag.maxPinnedImages,
			#diag.timedOutUris
		)
	)
end

return Manager
