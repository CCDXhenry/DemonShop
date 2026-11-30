-- 预制符文图腾配置表：登记每套图腾的 UV 遮罩贴图资产、服务端校验数据键与完成阈值
--!strict
export type TotemConfig = {
	id: string,
	maskTextureUri: string,
	maskDataKey: string,
	completeThreshold: number,
}

local Config = {}

Config.DefaultId = "DemonEye_01"

Config.List = {
	{
		id = "DemonEye_01",
		maskTextureUri = "rbxassetid://137255835821584",
		maskDataKey = "DemonEye_01",
		completeThreshold = 0.97,
	},
} :: { TotemConfig }

local byId: { [string]: TotemConfig } = {}
for _, entry in Config.List do
	byId[entry.id] = entry
end

Config.ById = byId

function Config.Get(id: string?): TotemConfig
	if id and byId[id] then
		return byId[id]
	end
	return Config.List[1]
end

function Config.PickRandom(rng: Random?): TotemConfig
	if #Config.List <= 1 then
		return Config.List[1]
	end
	local index = if rng then rng:NextInteger(1, #Config.List) else math.random(1, #Config.List)
	return Config.List[index]
end

return Config
