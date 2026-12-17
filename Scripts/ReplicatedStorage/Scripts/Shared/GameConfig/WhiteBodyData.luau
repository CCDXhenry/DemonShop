return {
	[1] = {
		["id"] = 1, -- 主键 ID（兼晶石品级：1=普通）
		["code"] = "Normal", -- 英文标识
		["name_t"] = "Soul Crystal", -- 对应晶石显示名称（本地化原串）
		["model"] = "WhiteR15-People", -- 角色模型模板名（ReplicatedStorage.Models.Characters）
		["spawnWeight"] = 80, -- 街头生成概率权重
		["maxHp"] = 30, -- 街头最大生命值
		["sellPrice"] = 20, -- 对应晶石基础出售价格（金币）
		["crystalColor"] = "#EAEFF9", -- 对应晶石颜色（十六进制 RGB，采样自普通白膜整体渲染主色）
	},
	[2] = {
		["id"] = 2, -- 主键 ID（兼晶石品级：2=黄金）
		["code"] = "Gold", -- 英文标识
		["name_t"] = "Gold Crystal", -- 对应晶石显示名称（本地化原串）
		["model"] = "WhiteR15-Gold", -- 角色模型模板名（ReplicatedStorage.Models.Characters）
		["spawnWeight"] = 15, -- 街头生成概率权重
		["maxHp"] = 60, -- 街头最大生命值
		["sellPrice"] = 60, -- 对应晶石基础出售价格（金币）
		["crystalColor"] = "#FFAA00", -- 对应晶石颜色（十六进制 RGB，采样自黄金白膜整体渲染主色）
	},
	[3] = {
		["id"] = 3, -- 主键 ID（兼晶石品级：3=钻石）
		["code"] = "Diamond", -- 英文标识
		["name_t"] = "Diamond Crystal", -- 对应晶石显示名称（本地化原串）
		["model"] = "WhiteR15-Diamond", -- 角色模型模板名（ReplicatedStorage.Models.Characters）
		["spawnWeight"] = 5, -- 街头生成概率权重
		["maxHp"] = 120, -- 街头最大生命值
		["sellPrice"] = 150, -- 对应晶石基础出售价格（金币）
		["crystalColor"] = "#8CDFF4", -- 对应晶石颜色（十六进制 RGB，采样自钻石白膜整体渲染主色）
	},
}
