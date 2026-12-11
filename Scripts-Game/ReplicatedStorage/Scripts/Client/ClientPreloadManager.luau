-- 客户端业务资产预加载与预热调度器：读取声明式清单并串联 AssetPreloader 与 AssetWarmup 生命周期。
--!strict
local Players = game:GetService("Players")

local AssetPreloader = require(script.Parent.AssetPreloader)
local AssetWarmup = require(script.Parent.AssetWarmup)
local Manifest = require(script.Parent.ClientPreloadManifest)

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
	local warmup = AssetWarmup.new()
	local unitWarmups: { [Instance]: UnitWarmupKind } = {}

	local criticalDone = false
	local function ReportCritical(snapshot: AssetPreloader.ProgressSnapshot): ()
		if not player or criticalDone then
			return
		end
		local critical = snapshot.byPriority[1]
		local progress = if critical and critical.total > 0 then critical.completed / critical.total else 1
		player:SetAttribute("PreloadCriticalProgress", progress)
		if progress == 1 then
			criticalDone = true
			player:SetAttribute("PreloadCriticalDone", true)
		end
	end

	local preloader = AssetPreloader.new({
		onProgress = ReportCritical,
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

	local run: Session = {
		preloader = preloader,
		warmup = warmup,
		unitWarmups = unitWarmups,
		connections = {},
		toolConnection = nil,
	}
	session = run

	RegisterBusinessAssets(run)
	-- 注册结束后才计算分母；没有 P1 下载时直接完成该阶段。
	ReportCritical(preloader:GetProgress())
	BindEquipment(run)
	warmup:Start()
	preloader:Start()

	if not preloader:WaitForIdle() or session ~= run then
		return
	end
	warmup:WaitForIdle()
end

return Manager
