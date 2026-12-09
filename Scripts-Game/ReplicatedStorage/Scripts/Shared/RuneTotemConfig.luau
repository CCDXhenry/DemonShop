-- 预制符文图腾配置查询：合并 GameConfig 默认图腾与 ReplicatedStorage.RuneStudioData 动态配置
--!strict
local GameConfig = require(script.Parent.GameConfig)
local RuneStudioStore = require(script.Parent.RuneStudioStore)

local Config = {}

local entries: { GameConfig.RuneTotemEntry } = {}
local byId: { [string]: GameConfig.RuneTotemEntry } = {}
local overrideRandomEnabled: boolean? = nil
local overrideDefaultId: string? = nil

local function OverrideToEntry(ov: RuneStudioStore.TotemOverride): GameConfig.RuneTotemEntry
	return {
		enabled = ov.enabled,
		id = ov.id,
		maskTextureUri = ov.maskTextureUri,
		sourceType = ov.sourceType,
		completeThreshold = ov.completeThreshold,
		partMinCoverage = ov.partMinCoverage,
		effects = {
			guide = {
				enabled = ov.guideEnabled,
				color = ov.guideColor,
				opacity = ov.guideOpacity,
			},
			strokeFlash = {
				enabled = ov.strokeFlashEnabled,
				intensity = ov.strokeFlashIntensity,
				seconds = ov.strokeFlashSeconds,
			},
			completionFlash = {
				enabled = ov.completionFlashEnabled,
				intensity = ov.completionFlashIntensity,
				seconds = ov.completionFlashSeconds,
			},
			strokeSound = {
				enabled = ov.strokeSoundEnabled,
				name = ov.strokeSoundName,
			},
			completionSound = {
				enabled = ov.completionSoundEnabled,
				name = ov.completionSoundName,
			},
		},
		brush = {
			color = ov.brushColor,
			pulseIntensity = ov.brushPulseIntensity,
			pulseSeconds = ov.brushPulseSeconds,
		},
	}
end

function Config.Reload(): ()
	table.clear(entries)
	table.clear(byId)
	overrideRandomEnabled = nil
	overrideDefaultId = nil

	for _, entry in GameConfig.Paint.Rune.Totems.entries do
		table.insert(entries, entry)
		byId[entry.id] = entry
	end

	local bundle = RuneStudioStore.ReadTotemOverrides()
	if bundle.randomEnabled ~= nil then
		overrideRandomEnabled = bundle.randomEnabled
	end
	if bundle.defaultId and bundle.defaultId ~= "" then
		overrideDefaultId = bundle.defaultId
	end
	for _, ov in bundle.entries do
		local entry = OverrideToEntry(ov)
		local existing = byId[entry.id]
		if existing then
			for i, item in entries do
				if item.id == entry.id then
					entries[i] = entry
					break
				end
			end
		else
			table.insert(entries, entry)
		end
		byId[entry.id] = entry
	end
end

Config.Reload()

function Config.GetAll(): { GameConfig.RuneTotemEntry }
	return entries
end

function Config.IsRandomEnabled(): boolean
	if overrideRandomEnabled ~= nil then
		return overrideRandomEnabled
	end
	return GameConfig.Paint.Rune.Totems.randomEnabled
end

function Config.GetDefaultId(): string
	if overrideDefaultId and byId[overrideDefaultId] then
		return overrideDefaultId
	end
	return GameConfig.Paint.Rune.Totems.defaultId
end

function Config.Get(id: string?): GameConfig.RuneTotemEntry
	if id and byId[id] then
		return byId[id]
	end
	local fallback = byId[Config.GetDefaultId()] or entries[1]
	return assert(fallback, "Default rune totem is not configured")
end

function Config.IsFlashEnabled(effect: GameConfig.RuneTotemFlashEffect): boolean
	return effect.enabled and effect.intensity > 0 and effect.seconds > 0
end

function Config.HasEnabled(): boolean
	for _, entry in entries do
		if entry.enabled then
			return true
		end
	end
	return false
end

function Config.PickRandom(rng: Random?): GameConfig.RuneTotemEntry?
	local enabled: { GameConfig.RuneTotemEntry } = {}
	for _, entry in entries do
		if entry.enabled then
			table.insert(enabled, entry)
		end
	end
	if #enabled <= 1 then
		return enabled[1]
	end
	local index = if rng then rng:NextInteger(1, #enabled) else math.random(1, #enabled)
	return enabled[index]
end

return Config
