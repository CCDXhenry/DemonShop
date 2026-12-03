-- 预制符文图腾配置查询：从 GameConfig 查找图腾并按启用状态抽取
--!strict
local GameConfig = require(script.Parent.GameConfig)

local Config = {}
local byId: { [string]: GameConfig.RuneTotemEntry } = {}
for _, entry in GameConfig.Paint.Rune.Totems.entries do
	byId[entry.id] = entry
end

function Config.Get(id: string?): GameConfig.RuneTotemEntry
	if id and byId[id] then
		return byId[id]
	end
	return assert(byId[GameConfig.Paint.Rune.Totems.defaultId], "Default rune totem is not configured")
end

function Config.IsFlashEnabled(effect: GameConfig.RuneTotemFlashEffect): boolean
	return effect.enabled and effect.intensity > 0 and effect.seconds > 0
end

function Config.HasEnabled(): boolean
	for _, entry in GameConfig.Paint.Rune.Totems.entries do
		if entry.enabled then return true end
	end
	return false
end

function Config.PickRandom(rng: Random?): GameConfig.RuneTotemEntry?
	local enabled: { GameConfig.RuneTotemEntry } = {}
	for _, entry in GameConfig.Paint.Rune.Totems.entries do
		if entry.enabled then table.insert(enabled, entry) end
	end
	if #enabled <= 1 then return enabled[1] end
	local index = if rng then rng:NextInteger(1, #enabled) else math.random(1, #enabled)
	return enabled[index]
end

return Config
