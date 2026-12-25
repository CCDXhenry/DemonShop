-- 游戏基础配置：保留参考框架结构，按业务域组织恶魔商店参数
--!strict
local GameConfig = {}

local replicatedStorage: ReplicatedStorage = game:GetService("ReplicatedStorage")
local core = replicatedStorage:WaitForChild("Core")
local coreScripts = core:WaitForChild("Scripts")
local coreSharedScripts = coreScripts:WaitForChild("Shared")
local DateTimeExtension = require(coreSharedScripts:FindFirstChild("DateTimeExtension"))

--游戏版本
GameConfig.GameVersion = "1.0.0" --  当前版本字符串，用于记录玩家首次进入的版本及统计构建版本
--本次AB测试版本
GameConfig.ABTestVersion = "1.0.0" -- 可获取玩家级 A/B 配置的最低首次进入版本，较早版本使用全局配置
--玩家存档数据版本
GameConfig.PlayerSaveInfoDataVersion = 0 -- 首次上线，沿用基础框架初始版本，不启用历史迁移
--正式版游戏id
GameConfig.GameId = 10784628883 -- 正式 Roblox 体验的 Universe ID，0 为未配置占位
if game.GameId == GameConfig.GameId then
	--大厅场景
	GameConfig.LobbyPlaceId = 109682318825761 -- 正式大厅场景的 Place ID，0 为未配置占位
	--游戏场景
	GameConfig.GamePlaceId = 107166315332853 -- 正式游戏场景的 Place ID，0 为未配置占位
	--清除玩家数据场景
	GameConfig.ClearDataStorePlaceId = 79772630560291 -- 清档传送目标的 Place ID，0 时不发起清档传送
else
	--大厅场景
	GameConfig.LobbyPlaceId = 110812537538556 -- 非正式环境使用的大厅场景 Place ID
	--游戏场景
	GameConfig.GamePlaceId = 91202462830255 -- 非正式环境使用的游戏场景 Place ID
	--清除玩家数据场景
	GameConfig.ClearDataStorePlaceId = 83125403445803 -- 清档传送目标的 Place ID，0 时不发起清档传送
end

--通行证id
GameConfig.GamePassId = {} :: { [string]: number } -- 基础通行证 ID 占位映射（场外永久道具统一走 ProductId）

--通行证价格
GameConfig.GamePassPrice = {} :: { [number]: number } -- 通行证 ID 到购买统计使用的价格映射，单位 Robux，空表表示未配置

-- 永久道具穿戴显隐与幻化设置（仅控制 3D 外观，不影响属性生效）
export type PermanentLoadoutSettings = {
	equippedBrushSkin: string, -- 当前出战的符文刷皮肤 ID（"Default" | "BloodMoon" | "MasterAbyss" 等）
	equippedCartSkin: string, -- P2 预留：当前出战的搬运车涂装 ID（默认 "Default"）
	showGoldPouchModel: boolean, -- 是否显示聚宝黄金钱袋 3D 挂件
	showStarterWalletModel: boolean, -- 是否显示恶魔零钱包 3D 挂件
	showMagnetBeltModel: boolean, -- 是否显示超导磁吸腰带与涡轮靴 3D 挂件
	showNightGogglesModel: boolean, -- 是否显示恶魔夜视护目镜 3D 挂件
	showVipCrownModel: boolean, -- P1 预留：是否显示恶魔领主王冠 3D 挂件
}

-- 永久道具账号级持久化数据（含 P1/P2 扩展预留字段）
export type PermanentSaveData = {
	ownedItemIds: { number }, -- 通过 DeveloperProduct 自购校验拥有的永久道具整型 ID 列表
	giftedItemIds: { number }, -- 通过同服队友赠送获得的永久道具整型 ID 列表
	reviveTalismanStock: number, -- 账号可用【恶魔替身护符】库存枚数（非负整数）
	unlockedBrushSkins: { string }, -- 已解锁的符文刷外观皮肤 ID 列表
	unlockedCartSkins: { string }, -- P2 预留：已解锁的搬运车涂装 ID 列表
	loadoutSettings: PermanentLoadoutSettings, -- 穿戴显隐与幻化设置
	dailyVipCannonLastClaimedUtc: string, -- P1 预留：每日黄金派对礼炮上次领取日期（YYYY-MM-DD）
	processedReceiptIds: { string }, -- 已处理过的 DeveloperProduct 订单 PurchaseId 幂等表
}

-- 局外永久升级项目英文键枚举（"startingCoins" | "brushSpeed" | "bonusDamage"）
export type PermanentUpgradeKey = string

-- 局外三项永久升级等级（0～5 非负整数）
export type PermanentUpgradeLevels = {
	startingCoins: number, -- 初始资金加成等级（0～5，每级 +10 DC）
	brushSpeed: number, -- 笔刷速度加成等级（0～5，每级 +5% 白膜画符与夜间法阵擦除速度，与笔刷倍率乘法叠加）
	bonusDamage: number, -- 额外攻击伤害加成等级（0～5，每级 +3% 直接攻击伤害）
}

-- 局内跨服写库失败时的待核对补发钻石记录
export type PendingDiamondReward = {
	roundId: string, -- 全局对局唯一标识，用于防重发幂等校验
	amount: number, -- 待补发钻石数量（非负整数）
	consumeFirstClaim: boolean, -- 补发落地时是否同时标记首次结算保底已领取
}

-- 钻石货币与局外成长账号级持久化数据（可兼容旧档缺省）
export type DiamondSaveData = {
	diamonds: number, -- 账号可用钻石余额（非负整数）
	firstSettlementClaimed: boolean, -- 是否已消耗首次结算 10 钻保底资格
	upgrades: PermanentUpgradeLevels, -- 三项局外永久升级等级
	settledRoundIds: { string }, -- 最近已发奖的全局对局 ID 定长列表（幂等防重发）
	processedUpgradeRequestIds: { string }, -- 最近已处理的永久升级请求 ID 定长列表（防连点/重放）
	pendingRewards: { PendingDiamondReward }?, -- 局内转场前写库失败时保留的待补发队列，回大厅后自动核销
}

-- 永久升级单次请求回执负载
export type DiamondUpgradeResult = {
	ok: boolean, -- 本次请求是否成功或命中同一请求幂等成功
	requestId: string?, -- 客户端生成的一次性请求标识，用于对应锁定态解锁
	errorCode: string?, -- 失败错误码（"InvalidKey" | "LevelMismatch" | "MaxLevel" | "InsufficientDiamonds" | "Busy"）
	shortage: number?, -- 余额不足时还差的钻石枚数
}

--玩家设置信息
export type SettingInfo = {
	--背景音乐音量
	bgmVolume: number,
	--音效音量
	soundEffectVolume: number,
	--是否开启振动
	vibrationOn: boolean,
}
export type DateTimeTable = DateTimeExtension.DateTimeTable

-- 个人断线重连快照（账号存档可选字段，无待重连对局时为 nil）
export type ReconnectSaveData = {
	matchId: string, -- 所属对局唯一 ID（GUID）
	roundId: string, -- 对局结算幂等 ID（与 settledRoundIds 对齐防重发钻）
	accessCode: string, -- 原始 ReservedServerAccessCode（存活回连与销毁重建共用）
	expiresAt: number, -- 个人重连截止 Unix 时间戳（秒，预写/离场时设为 now + 600）
	coins: number, -- 局内金币（覆盖 SessionOnly 初始值）
	levels: { [string]: number }, -- 个人商店升级等级（PersonalRules.Levels）
	starterCoinsGranted: boolean, -- 是否已领开局启动资金（防重连重复发放）
	upgradeStarterCoinsGranted: boolean, -- 是否已领局外升级启动资金（防重连重复发放）
	leftDayIndex: number, -- 离场/预写时所在天数（用于大厅放弃/过期/原局已结束时幂等补发提前离场钻）
	pendingTalismanOnLeave: boolean, -- 离场瞬间是否处于复活护符决策倒计时中（回连直接按个人战败结算防白嫖）
	potions: { number }, -- 个人背包/手持药水紧凑数组（按品质 1/2/3 计数 [普通, 金色, 钻石]）
}

-- 大厅断线重连弹窗下发载荷（服务端 → 客户端）
export type ReconnectOfferPayload = {
	matchId: string, -- 待重连对局 ID
	dayIndex: number, -- 展示天数（公共表有效时取 record.d，查表失败兜底取 leftDayIndex）
	coins: number, -- 展示局内金币
	expiresAt: number, -- 个人重连截止 Unix 时间戳（秒）
	lookupFailed: boolean, -- 是否因公共表查表异常进入兜底重试态
	abandonDiamonds: number, -- 当前立即放弃或过期可结算的提前离场钻数量（含首局保底判定）
	maxPotentialDiamonds: number, -- 重连并完成对局最高可获得的钻石数量（动态取 SettlementDiamondRewards 最大值）
	firstFloorActive: boolean, -- 本次提前离场结算是否触发首局保底
}

-- 大厅断线重连操作结果载荷（服务端 → 客户端）
export type ReconnectResultPayload = {
	action: "Accept" | "Abandon" | "Expire" | "Retry", -- 触发的操作类型
	ok: boolean, -- 是否成功
	closeWindow: boolean, -- 客户端是否应关闭 ReconnectWindow
	errorCode: string?, -- 失败错误码（如 "LookupFailed" / "TeleportFailed" / "Expired"）
	diamondsAwarded: number?, -- 放弃或过期时本次补发的提前离场钻数量
}

--玩家配置信息
export type PlayerConfigInfo = { [string]: string | number | boolean }
export type PlayerSaveInfo = {
	coins: number, -- 本项目金币扩展
	--数据版本
	dataVersion: number,
	--首次进入游戏的时间
	firstEnterTime: number,
	--首次进入游戏的版本
	firstEnterVersion: string,
	--玩家累计游戏时间
	gameTime: number,
	--玩家累计登录天数
	loginDays: number,
	--玩家最后在线日期时间戳
	lastOnlineDateUTC: number,
	--设置信息
	settingInfo: SettingInfo,
	--已拥有的通行证列表
	ownedGamePassList: { number },
	--场外永久型道具存档数据（可兼容旧档缺省）
	permanentData: PermanentSaveData?,
	--钻石货币与局外永久升级存档数据（可兼容旧档缺省，缺省补零）
	diamondData: DiamondSaveData?,
	--新手引导是否已完成（白膜手动全流程，可兼容旧档缺省，缺省视为 false）
	manualTutorialCompleted: boolean?,
	--断线重连个人快照（可选字段，无待重连对局时为 nil）
	reconnectData: ReconnectSaveData?,
}
export type PlayerInfo = PlayerSaveInfo & {
	--玩家信息是否发生变化
	playerInfoChanged: boolean,
	--本次上线时间
	timeOfThisLogin: number,
	--玩家的国家/地区
	countryRegion: string,
	--玩家最后在线日期
	lastOnlineDate: DateTimeExtension.DateTimeTable,
	--已拥有的通行证映射
	ownedGamePassMap: { [number]: boolean },
	--玩家配置信息
	playerConfigInfo: PlayerConfigInfo,
}

--内购订单信息
export type ReceiptInfo = {
	PurchaseId: string,
	PlayerId: number,
	ProductId: number,
	PlaceIdWherePurchased: number,
	CurrencySpent: number,
	CurrencyType: Enum.CurrencyType,
}

-- 默认永久道具账号存档构造（保留在表外作为纯数据工厂）
function GameConfig.CreateDefaultPermanentData(): PermanentSaveData
	return {
		ownedItemIds = {}, -- 初始未拥有任何直购永久道具
		giftedItemIds = {}, -- 初始未收到任何获赠永久道具
		reviveTalismanStock = 0, -- 初始替身护符库存为 0 枚
		unlockedBrushSkins = { "Default" }, -- 默认解锁标准基础符文刷外观
		unlockedCartSkins = { "Default" }, -- P2 预留：默认解锁标准搬运车涂装
		loadoutSettings = {
			equippedBrushSkin = "Default", -- 默认出战基础符文刷外观
			equippedCartSkin = "Default", -- P2 预留：默认搬运车涂装
			showGoldPouchModel = true, -- 默认显示黄金钱袋挂件
			showStarterWalletModel = true, -- 默认显示恶魔零钱包挂件
			showMagnetBeltModel = true, -- 默认显示超导磁吸腰带与涡轮靴
			showNightGogglesModel = true, -- 默认显示恶魔夜视护目镜
			showVipCrownModel = true, -- P1 预留：默认显示领主王冠
		},
		dailyVipCannonLastClaimedUtc = "", -- P1 预留：尚未领取每日礼炮
		processedReceiptIds = {}, -- 初始无已处理赠礼订单号
	}
end

-- 默认钻石货币与局外永久升级存档构造（旧档缺省时自动补零）
function GameConfig.CreateDefaultDiamondData(): DiamondSaveData
	return {
		diamonds = 0, -- 新玩家或旧档补全初始钻石余额为 0
		firstSettlementClaimed = false, -- 尚未领取首次结算 10 钻保底奖励
		upgrades = {
			startingCoins = 0, -- 初始资金升级初始 0 级
			brushSpeed = 0, -- 笔刷速度升级初始 0 级
			bonusDamage = 0, -- 额外攻击伤害升级初始 0 级
		},
		settledRoundIds = {}, -- 初始无已结算发奖对局记录
		processedUpgradeRequestIds = {}, -- 初始无已处理升级请求号
		pendingRewards = {}, -- 初始无待补发钻石记录
	}
end

-- 默认初始金币与新档初始金币统一真值源（非负整数）
local DEFAULT_STARTING_COINS = 0

--默认玩家存档
function GameConfig.CreateDefaultPlayerSaveInfo(now: number?): PlayerSaveInfo -- now 可传 Unix 时间戳（秒），省略时取服务器当前时间
	local timestamp = math.floor(now or os.time())
	local nowDate: DateTimeExtension.DateTimeTable = DateTimeExtension.GetDate(DateTime.fromUnixTimestamp(timestamp))
	return {
		dataVersion = GameConfig.PlayerSaveInfoDataVersion, -- 新存档使用的结构版本号
		coins = DEFAULT_STARTING_COINS, -- 新玩家初始金币，非负整数
		firstEnterTime = timestamp, -- 首次进入体验的 Unix 时间戳，秒
		firstEnterVersion = GameConfig.GameVersion, -- 首次进入体验时的版本字符串
		gameTime = 0, -- 累计在线时长，秒，新存档从 0 开始
		loginDays = 1, -- 累计登录天数，首次进入计为第 1 天
		lastOnlineDateUTC = DateTime.fromUniversalTime(nowDate.Year, nowDate.Month, nowDate.Day).UnixTimestamp, -- 最后在线日期对应的 UTC 零点 Unix 时间戳，秒，用于按天统计登录
		settingInfo = { -- 新玩家的音量和振动设置
			bgmVolume = 1, -- 背景音乐初始音量，0～1，1 为满音量
			soundEffectVolume = 1, -- 音效初始音量，0～1，1 为满音量
			vibrationOn = true, -- 新玩家是否默认启用振动
		},
		ownedGamePassList = {}, -- 已拥有的通行证 ID 列表，初始为空
		permanentData = GameConfig.CreateDefaultPermanentData(), -- 场外永久型道具默认账号数据
		diamondData = GameConfig.CreateDefaultDiamondData(), -- 钻石与局外永久升级默认账号数据
		manualTutorialCompleted = false, -- 新玩家默认未完成白膜手动全流程新手引导
		reconnectData = nil, -- 新玩家默认无待重连对局快照
	}
end

--客户端自己的玩家信息
export type ClientLocalPlayerSaveInfo = {
	coins: number, -- 本地金币展示扩展
	--设置信息
	settingInfo: SettingInfo,
	--已拥有的通行证列表
	ownedGamePassList: { number },
	--场外永久型道具存档数据
	permanentData: PermanentSaveData?,
	--钻石货币与局外永久升级存档数据
	diamondData: DiamondSaveData?,
	--新手引导是否已完成（白膜手动全流程）
	manualTutorialCompleted: boolean?,
}
export type ClientLocalPlayerInfo = ClientLocalPlayerSaveInfo & {
	--已拥有的通行证映射
	ownedGamePassMap: { [number]: boolean },
	--玩家配置信息
	playerConfigInfo: PlayerConfigInfo,
}

--客户端其他玩家信息
export type ClientOtherPlayerSaveInfo = {}
export type ClientOtherPlayerSyncInfo = ClientOtherPlayerSaveInfo & {}
export type ClientOtherPlayerInfo = ClientOtherPlayerSyncInfo & {}

-- ============================================================================
-- 业务域目录（按域分表维护，保持普通表以支持离线测试覆写）
--   1. System     - 统计上报、存档续租、远程配置、BGM 与诊断开关
--   2. Assets     - 跨系统共用的 R15/R6 动画、回退音效与图标资产
--   3. Player     - 玩家交互距离/携带上限、经济奖励与冲刺体力
--   4. Combat     - 近战判定、枪械弹道、持枪步态与受击反馈表现
--   5. Npc        - 街道白膜生成、移动状态机、RVO 避障与表情纹理
--   6. Paint      - 画符笔刷、机位、翻面、曲面纹理、网络同步与图腾目录
--   7. Processing - 祭坛转化、存放池/落料区/药水架展示上限
--   8. Automation - 自动化产线节拍、解锁底盘、地狱打手与自动店员
--   9. Horror    - 昼夜光照、夜间危机、怪物与复活观战
--  10. PlayerDamagePresentation - 受伤和死亡时的屏幕、角色与音效反馈
--  11. PlayerHealthBar - 头顶血条的显示和动画
-- ============================================================================

-- 导出类型（保留在顶层供各业务脚本引用）
type GuideEffect = { enabled: boolean, color: Color3, opacity: number }
export type RuneTotemFlashEffect = { enabled: boolean, intensity: number, seconds: number }
type SoundEffect = { enabled: boolean, name: string }
export type RuneTotemEffects = {
	guide: GuideEffect,
	strokeFlash: RuneTotemFlashEffect,
	completionFlash: RuneTotemFlashEffect,
	strokeSound: SoundEffect,
	completionSound: SoundEffect,
}
type EffectOverrides = {
	guide: GuideEffect?,
	strokeFlash: RuneTotemFlashEffect?,
	completionFlash: RuneTotemFlashEffect?,
	strokeSound: SoundEffect?,
	completionSound: SoundEffect?,
}

export type RuneTotemBrush = { color: Color3, pulseIntensity: number, pulseSeconds: number }

export type RuneTotemSourceType = "UVMask" | "FrontProjection"

export type RuneTotemEntry = {
	enabled: boolean,
	id: string,
	maskTextureUri: string,
	sourceType: RuneTotemSourceType?,
	completeThreshold: number,
	partMinCoverage: number,
	effects: RuneTotemEffects,
	brush: RuneTotemBrush,
}

type TotemEntryOverrides = {
	enabled: boolean?,
	sourceType: RuneTotemSourceType?,
	completeThreshold: number?,
	partMinCoverage: number?,
	effects: RuneTotemEffects?,
	pulseIntensity: number?,
	pulseSeconds: number?,
}

-- 依据笔刷主题色派生压暗去饱和的未激活暗纹引导色，兼顾主题辨识度与白膜底图对比度。
local function DeriveRuneGuideColor(brushColor: Color3): Color3
	local h, s, v = brushColor:ToHSV()
	local guideS = math.clamp(s * 0.55, 0.28, 0.52)
	local maxV = if h >= 0.08 and h <= 0.55 then 0.44 else 0.50
	local guideV = math.clamp(v * 0.48, 0.34, maxV)
	return Color3.fromHSV(h, guideS, guideV)
end

-- 覆盖某项时传入完整效果配置，如 MakeRuneTotemEffects({ strokeSound = { enabled = false, name = "PaintStroke" } })。
-- 透明度及强度为 0～1，时长单位为秒，音效名对应 ReplicatedStorage.Sounds 下的模板。
local function MakeRuneTotemEffects(overrides: EffectOverrides?, defaultGuideColor: Color3?): RuneTotemEffects
	local custom: EffectOverrides = overrides or {}
	return {
		guide = custom.guide or { -- 未激活图腾的绘制引导
			enabled = true, -- 是否显示未激活图腾的引导
			color = defaultGuideColor or Color3.fromRGB(96, 72, 128), -- 未激活图腾引导的颜色
			opacity = 0.58, -- 未激活引导的不透明度，0～1
		},
		strokeFlash = custom.strokeFlash or { -- 玩家落笔时的炽热余晖冷却效果
			enabled = true, -- 是否启用落笔炽热余晖
			intensity = 0.75, -- 落笔炽热余晖的峰值强度，0～1
			seconds = 0.35, -- 落笔炽热余晖的平滑冷却时长，秒，0 时关闭
		},
		completionFlash = custom.completionFlash or { -- 图腾覆盖达标时的闪烁效果
			enabled = true, -- 是否启用达标闪烁
			intensity = 1, -- 达标闪烁的强度，0～1
			seconds = 0.35, -- 达标闪烁持续时长，秒，0 时关闭
		},
		strokeSound = custom.strokeSound or { -- 玩家落笔时的音效
			enabled = true, -- 是否播放落笔音效
			name = "PaintStroke", -- 落笔音效在 ReplicatedStorage.Sounds 下的模板名
		},
		completionSound = custom.completionSound or { -- 图腾覆盖达标时的音效
			enabled = true, -- 是否播放达标音效
			name = "PaintComplete", -- 达标音效在 ReplicatedStorage.Sounds 下的模板名
		},
	}
end

-- 顺序为笔尖主题色、落笔脉冲倍率、时长（秒）；倍率或时长设为 0 时关闭脉冲。
local function MakeRuneTotemBrush(color: Color3, pulseIntensity: number?, pulseSeconds: number?): RuneTotemBrush
	return {
		color = color, -- 笔尖的主题颜色
		pulseIntensity = pulseIntensity or 1, -- 落笔脉冲的强度倍率，0 关闭脉冲
		pulseSeconds = pulseSeconds or 0.18, -- 落笔脉冲的持续时长，秒，0 关闭脉冲
	}
end

-- 构造单条符文图腾配置；默认参与随机抽取，总覆盖率 0.9、单部位最低覆盖率 0.85、使用默认特效与笔刷脉冲。
local function MakeRuneTotemEntry(
	id: string,
	maskTextureUri: string,
	brushColor: Color3,
	overrides: TotemEntryOverrides?
): RuneTotemEntry
	local custom: TotemEntryOverrides = overrides or {}
	return {
		enabled = if custom.enabled ~= nil then custom.enabled else true, -- 是否参与新批次的随机抽取
		id = id, -- 图腾唯一标识，与预烘焙位图的键一致
		maskTextureUri = maskTextureUri, -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
		sourceType = custom.sourceType or "UVMask", -- 纹理源类型：UVMask（已烘焙 UV）或 FrontProjection（正面投影直出）
		completeThreshold = custom.completeThreshold or 0.95, -- 自动补满所需的总覆盖率，0～1
		partMinCoverage = custom.partMinCoverage or 0.95, -- 自动补满所需的每个有效部位最低覆盖率，0～1
		effects = custom.effects or MakeRuneTotemEffects(nil, DeriveRuneGuideColor(brushColor)), -- 该图腾的引导、闪烁和音效配置
		brush = MakeRuneTotemBrush(brushColor, custom.pulseIntensity, custom.pulseSeconds), -- 笔尖主题色和落笔脉冲配置
	}
end

-- ============================================================================
-- 1. System（服务、统计、存档与调试开关）
-- ============================================================================
GameConfig.System = {
	Analytics = {
		FlushInterval = 8, -- 自定义统计批量发送及失败重试间隔，秒
		Enabled = true, -- 启用自定义统计上报（对齐 17432470623 基线；Studio 环境仅打印日志不发 HTTP）
		Endpoint = "https://cloudapi.sixcubeapis.com/log_event", -- 自定义统计 HTTP 上报地址（对齐 17432470623 基线）
		ProjectId = "", -- 外部统计项目标识；留空时由 AnalyticsTool 默认取 tostring(game.GameId)
		ShowDebugLog = true, -- 是否在服务端打印 AnalyticsAddCustomEvent 调试日志（Studio 下仅日志不入库）
		GameAnalyticsEnabled = false, -- 独立 GA 开关；需服务端配置本项目密钥
	},
	Save = {
		Interval = 30, -- 保存及续租间隔，秒
		LeaseSeconds = 120, -- 存档会话有效期，秒
		ShutdownSeconds = 25, -- 基础存档和统计共用的关服预算，秒
	},
	RemoteConfig = {
		Enabled = false, -- 默认不调用 ConfigService
		DefaultPlayerConfig = {} :: PlayerConfigInfo, -- 未启用或获取配置失败时使用
	},
	SettingRequestInterval = 0.12, -- 每玩家设置/资料请求最小间隔，秒
	BGMTemplate = "BGMDay", -- SoundService 中的白天背景音乐模板，空字符串关闭背景音乐
	NightBGMTemplate = "BGMNight", -- 夜间模板未填素材时沿用白天背景音乐
	PaintBGMTemplate = "BGMPaint", -- 工作台白膜画符时的背景音乐模板，留空或模板 SoundId 为空时进入画符将淡出静音昼夜背景音乐
	DebugAttackLog = false, -- 攻击链路双端诊断 print 开关，排查完毕后可设为 false
}

-- ============================================================================
-- 2. Assets（跨系统共用资产 URI）
-- ============================================================================
GameConfig.Assets = {
	Animations = {
		R15 = {
			SitBench = "rbxassetid://137376647496010", -- 坐姿动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			LeanWall = "rbxassetid://115754657199972", -- 靠墙动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			InspectShop = "rbxassetid://108762222412019", -- 看店动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			InteractVending = "rbxassetid://99368155349543", -- 操作设备动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			IdleStretch = "rbxassetid://116130658290077", -- 伸展动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			IdleAdjustCoat = "rbxassetid://89234253942891", -- 整理衣服动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			SocialChat = "rbxassetid://138330745274839", -- 交谈动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			SocialWave = "rbxassetid://110330963812277", -- 挥手动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			LimpRun = "rbxassetid://88541207944963", -- 护腰动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			CowerLoop = "rbxassetid://104140494815363", -- 护头动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			SitEnter = "rbxassetid://136183242147830", -- 坐下动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			SitExit = "rbxassetid://96743269780243", -- 起身动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			SurpriseRise = "rbxassetid://106400874856499", -- 惊起动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			WitnessStepBack = "rbxassetid://78949196182466", -- 后退动画资产 URI，使用项目群组发布版本，留空时跳过该轨道
			Idle = "rbxassetid://507766666", -- 白膜及自动化角色使用的 R15 待机动画资产 URI
			Walk = "rbxassetid://507777826", -- Roblox 标准 R15 行走动画
			WalkSleepy = "rbxassetid://127652124548859", -- S1 日常主步态：困倦拖步（2.8～3.2 studs/s）
			WalkHandsBack = "rbxassetid://82620292297759", -- S1 日常主步态：背手踱步（3.0～3.5 studs/s）
			WalkPocket = "rbxassetid://136100729986133", -- S1 日常主步态：松肩插兜轮廓步态（3.3～3.9 studs/s）
			WalkCurious = "rbxassetid://113032610535561", -- S1 日常主步态：好奇扫视橱窗步态（3.5～4.2 studs/s）
			WalkShy = "rbxassetid://137691571793898", -- S1 日常主步态：缩肩胆小快步（3.8～4.6 studs/s）
			WalkSocial = "rbxassetid://99916722943739", -- S1 日常主步态：开放社交步态（4.0～4.8 studs/s）
			WalkConfident = "rbxassetid://137258366370243", -- S1 日常主步态：自信大步（4.5～5.2 studs/s）
			WalkBrisk = "rbxassetid://102729483723776", -- S1 日常主步态：急行赶路步态（5.5～6.5 studs/s）
			Run = "rbxassetid://507767714", -- 标准 R15 跑步动画
			HitStagger = "rbxassetid://129657872289214", -- 白膜受击僵直期间播放的 R15 循环晃动动画资产 URI（留空时退回程序末态保持）
			ZombieIdle1 = "rbxassetid://112730790626385", -- 夜间街道白膜僵尸待机变体 1：驼背歪头喘息（群组 33977495 发布）
			ZombieIdle2 = "rbxassetid://125538763846033", -- 夜间街道白膜僵尸待机变体 2：抽搐爪状警戒（群组 33977495 发布）
			ZombieIdle3 = "rbxassetid://79833798439978", -- 夜间街道白膜僵尸待机变体 3：写实松弛歪头慢晃（参考视频 5.6s 长循环，群组 33977495 发布）
			ZombieWalk1 = "rbxassetid://113666079836209", -- 夜间街道白膜僵尸行走变体 1：双臂前伸拖步（群组 33977495 发布）
			ZombieWalk2 = "rbxassetid://111883852192427", -- 夜间街道白膜僵尸行走变体 2：瘸腿跛行拖拽（群组 33977495 发布）
			ZombieWalk3 = "rbxassetid://93661678985317", -- 夜间街道白膜僵尸行走变体 3：写实死沉下垂拖步（群组 33977495 发布）
			ZombieRun1 = "rbxassetid://122871930316298", -- 夜间街道白膜僵尸受惊疯跑（群组 33977495 发布）
			WeaponSlash = "rbxassetid://18297503195", -- 武器 Tool 未挂 Slash 时的回退挥击，自动化店员共用
			BodyCarry = "rbxassetid://89598260606497", -- 玩家与 R15 打手左手徒手扛人动画资产
			BruteRest = "rbxassetid://116130658290077", -- R15 兜底地狱打手拾取后冷却休息动画资产 URI
			ClerkCarry = "rbxassetid://99312106507906", -- 自动店员搬运药水动画资产
		},
		R6 = {
			Idle = "rbxassetid://180435571", -- Roblox 标准 R6 待机动画
			RestAlert = "rbxassetid://92089369527577", -- R6 地狱打手站岗警戒休息动画（呼吸起伏+左右环顾、双脚锁地，群组 33977495 发布，留空时回退 R6.Idle）
			Walk = "rbxassetid://180426354", -- Roblox 标准 R6 行走动画
			ToolHold = "rbxassetid://72538748032205", -- R6 打手纯右臂持握动画（仅含 Right Arm 轨道、不覆盖 Torso 与双腿，群组 33977495 发布）
			ToolSlash = "rbxassetid://129967390", -- 地狱打手木棍挥击动画
			BodyCarry = "rbxassetid://80288880701579", -- R6 打手左手徒手扛人动画资产（非空时生效）
			BruteRest = "rbxassetid://92897235086785", -- R6 地狱打手拾取白膜后冷却期间的站立微喘与左右环顾巡视动画
		},
	},
	Sounds = {
		WeaponSlash = "rbxassetid://91452841866894", -- 武器 Tool 未挂 SlashSound 时的回退挥击音效
	},
	Icons = {
		Potion = "rbxassetid://129169793779408", -- 工具栏晶石槽图标（纯白灰阶可染色灵魂晶石图标）
		ReviveTalisman = "rbxassetid://79775456444361", -- 工具栏与复活弹窗共用的替身护符专属图标
		StarLit = "rbxassetid://137755596772492", -- 商店武器与背包星级进度条亮星图标
		StarEmpty = "rbxassetid://77638980912432", -- 商店武器与背包星级进度条未点亮暗星槽位图标
		StarSpark = "rbxassetid://116482421893470", -- 商店升星强反馈动效四散星芒粒子图标
	},
}

-- ============================================================================
-- 3. Player（玩家交互、经济与冲刺）
-- ============================================================================
GameConfig.Player = {
	Interaction = {
		Range = 8, -- 工位与物品交互距离，studs
		PickupServerRangeBuffer = 3, -- 服务端物品拾取距离同步容差（叠加在 Range 上，覆盖移动与布娃娃同步延迟），studs
		SurfaceRange = 7.5, -- 第一人称下玩家到大型工位/商店/展台包围盒表面的最大交互距离，studs
		FallbackSurfaceRange = 5.5, -- 准星未直接指中目标时，身前宽扇区自动兜底锁定的表面距离上限，studs
		ItemFallbackRange = 5.5, -- 地面可拾取物（白膜/药水）未直接瞄准时的水平兜底距离上限，studs
		ItemFallbackHeight = 5.5, -- 地面可拾取物兜底锁定允许的垂直高度差上限，studs
		RaycastSphereRadius = 0.4, -- 准星中心球形扫掠半径（提升对细小药水/白膜边缘的容错），studs
		FallbackConeDot = 0.25, -- 身前兜底锁定的视角水平前向点积下限（约 ±75° 扇区），-1～1
		FocusHysteresisSeconds = 0.08, -- 目标切换防抖滞回时长，秒（避免边界处频繁闪烁）
		StandSurfaceRange = 8.0, -- 永久商品展台在第一人称下的表面交互距离上限，studs
		ServerStationSurfaceBuffer = 3.0, -- 服务端工位包围盒表面距离校验额外容差，studs（覆盖移动与网络延迟）
		CarryVisibleLimit = 8, -- 玩家与打手搬运工具共用的可见白膜实体上限，超出部分计入逻辑数量并由 3D 数量牌显示
		CarryAnimationFade = 0.15, -- 拾取肩扛动作淡入淡出时间，秒
		ToolbarSlotLimit = 9, -- 底部工具栏可见槽位数
	},
	Economy = {
		SessionOnly = true, -- 本局化经济：进服与重开重置为 StartingCoins，写库时金币固定归零
		StartingCoins = DEFAULT_STARTING_COINS, -- 本局化模式下每位玩家每局开局与重开的基础初始金币，非负整数（与永久道具/局外升级加成叠加；写库时仍固定归零）
		MaximumCoins = 9007199254740000, -- 保持整数精确的金币上限
	},
	Sprint = { -- 玩家冲刺体力、基础速度、状态同步与服务端移动校验参数
		walkSpeed = 16, -- 玩家基础步行速度，studs/s
		sprintSpeed = 22, -- 玩家冲刺移动速度，studs/s
		stamina = 100, -- 满体力值，点
		drainPerSecond = 25, -- 冲刺时每秒消耗的体力点数
		recoverPerSecond = 20, -- 允许恢复后每秒恢复的体力点数
		recoverDelay = 0.6, -- 结束冲刺至开始恢复体力的等待时长，秒
		restartStamina = 20, -- 体力耗尽后允许再次冲刺的最低体力值，点
		replicationInterval = 0.1, -- 服务端同步冲刺体力等状态的间隔，秒
		speedCheckInterval = 0.2, -- 服务端检查移动距离的间隔，秒
		speedTolerance = 3, -- 服务端移动校验允许的额外速度，studs/s
		distanceTolerance = 7, -- 服务端移动校验可积累的距离余量上限，studs
	},
}

-- ============================================================================
-- 4. Combat（近战、枪械、横移步态与受击反馈）
-- ============================================================================
GameConfig.Combat = {
	Melee = {
		Windup = 0.16, -- 近战从挥击到校验命中的前摇时长，秒
		CooldownTolerance = 0.06, -- 近战服务端冷却宽限，秒
		ServerRangeBuffer = 12, -- 近战服务端在武器射程外附加的距离缓冲，studs
		MaxTargets = 32, -- 单次近战可上报的目标数上限
		AnimationFade = 0.05, -- 挥击动画播放与停止时的淡入淡出时长，秒
		SwingConeDot = 0.15, -- 近战挥击前方扇形判定点积下限，-1～1
		SwingTrailSeconds = 0.22, -- 木棍挥击时棒尖拖尾开启时长，秒
		HitboxHeight = 6, -- 近战挥击垂直高度容差，studs（避免跨楼层误击）
		CloseHitRadius = 2.8, -- 近战贴脸全向保底命中半径，studs
		HeadshotRayBuffer = 0.15, -- 近战准星射线未直接命中头部部件时的球体兜底缓冲半径，studs
	},
	Gun = {
		BulletSpeed = 160, -- 子弹飞行速度，studs/s
		HitboxHeight = 6, -- 弹道扫掠盒垂直高度，studs（避免跨楼层误击）
		MaxLifetime = 2.5, -- 子弹最大存活时长，秒
		FireIntervalTolerance = 0.85, -- 服务端射击冷却最短间隔相对武器表发射间隔的倍率，用于容纳网络抖动
		PendingLifetime = 4.0, -- 服务端待验证子弹记录保留时长，秒
		ServerRangeBuffer = 16, -- 服务端命中射程容差缓冲，studs
		MuzzleOriginTolerance = 14, -- 服务端枪口起点距角色根节点允许最大偏差，studs
		AimAssistAroundRadius = 5, -- 射击辅助瞄准：玩家周围全向半径，studs
		AimAssistFanHalfAngleDegrees = 15, -- 射击辅助瞄准：前方扇形半角，度
		TouchCameraOffset = Vector3.zero, -- 触屏持枪时角色相机的本地偏移，studs（第一人称下归零，避免镜头偏移出头部）
		SoundFadeOutSpeed = 5, -- 松手后循环枪声每秒衰减的初始音量倍数
		ExplosionEffectScaleDivisor = 10, -- 榴弹爆炸特效基准缩放半径，studs
		HitscanVisualSpeed = 500, -- 即点即中枪械纯装饰子弹模型的极速飞掠速度，studs/s
		HitscanVisualMinDuration = 0.03, -- 即点即中极速装饰子弹最短可见时长，秒（避免极近距离单帧闪消失）
		ReticleTargetColor = Color3.fromRGB(255, 72, 72), -- 即点即中枪械准星瞄中可命中目标时的高亮警示颜色
	},
	Strafe = { -- 持枪横移与倒退步态参数
		maxYawDegrees = 75, -- 下半身相对瞄准方向的最大水平偏转角，度
		enterReverseDegrees = 105, -- 进入倒退步态的相对移动夹角阈值，度（大于此值切入倒退）
		exitReverseDegrees = 80, -- 退出倒退步态的相对移动夹角阈值，度（小于此值切回正向，构成滞回防抖）
		turnRate = 18, -- 移动转向时的指数平滑速率，1/s（约 0.08~0.12s 到位）
		returnRate = 14, -- 停步或滞空回正时的指数平滑速率，1/s
		localMoveThreshold = 0.05, -- 本地玩家判定为移动中的最小 MoveDirection 长度
		remoteSpeedThreshold = 1.0, -- 远端玩家判定为移动中的最小水平速度，studs/s
	},
	HitFeedback = {
		PosePeakSeconds = 0.05, -- 受击姿势过渡到最大偏转的时长，秒，应短于姿势总时长
		PoseSeconds = 0.35, -- 第一档受击姿势从起始到恢复的总时长，秒
		SecondPoseSeconds = 0.45, -- 第二档受击姿势从起始到恢复的总时长，秒
		HealthSeconds = 1.5, -- 受击白膜头顶血条显示时长，秒
		PoseAngle = math.rad(24), -- 第一档受击的前后及左右倾斜峰值，运行值为弧度
		SecondPoseAngle = math.rad(32), -- 第二档受击的前后及左右倾斜峰值，运行值为弧度
		TwistAngle = math.rad(12), -- 受击时绕垂直轴的扭转峰值，运行值为弧度
		HeadScale = 0.65, -- 头部相对躯干的反向偏转倍率
		ArmScale = 1.2, -- 手臂相对躯干的反向偏转倍率
		LimbDelay = 0.025, -- 手臂受击姿势相对躯干的延迟，秒
		EffectSeconds = 0.18, -- 普通命中闪光、放射线与扩散环的播放时长，秒
		FinalEffectSeconds = 0.28, -- 击倒闪光、放射线与扩散环的播放时长，秒
		EffectPoolSize = 12, -- 每个客户端可复用的命中特效实例组上限，组
		EffectDistance = 80, -- 相机可触发命中特效的最大距离，studs
		EffectRayCount = 8, -- 每组命中特效的放射线数量，条
		EffectRingSegments = 16, -- 每组命中特效的扩散环分段数，段
		EffectRadius = 1.25, -- 普通命中特效计算扩散范围的基准半径，studs
		FinalEffectScale = 1.45, -- 击倒特效相对普通命中的半径倍率
		FinalEmitScale = 1.5, -- 击倒或爆头命中时粒子受击特效的发射数量倍率
		EffectThickness = 0.065, -- 放射线与扩散环的几何厚度，studs
		RayLengthScale = 0.65, -- 放射线初始长度相对特效基准半径的倍率
		RayStartRadius = 0.3, -- 放射线起始偏移相对特效基准半径的倍率
		RingStartRadius = 0.25, -- 扩散环起始半径相对特效基准半径的倍率
		FlashColor = Color3.fromRGB(255, 249, 224), -- 命中特效中心闪光颜色
		RayColor = Color3.fromRGB(255, 194, 66), -- 命中特效放射线和扩散环颜色
		StopSeconds = 0.045, -- 普通命中时本地挥击动画的短暂停顿时长，秒
		FinalStopSeconds = 0.07, -- 击倒时本地挥击动画的短暂停顿时长，秒
		Window = 0.5, -- 客户端近战命中反馈去重与表现窗口时长，秒
		PredictionLifetime = 2, -- 客户端已撤销的受击预测记录保留时长，秒
		CameraSeconds = 0.12, -- 普通命中时镜头抖动时长，秒
		FinalCameraSeconds = 0.18, -- 击倒时镜头抖动时长，秒
		CameraAngle = math.rad(0.6), -- 普通命中时镜头抖动的基准角幅值，运行值为弧度
		FinalCameraAngle = math.rad(1), -- 击倒时镜头抖动的基准角幅值，运行值为弧度
		CameraOffset = 0.06, -- 普通命中时镜头抖动的水平位移峰值，studs
		FinalCameraOffset = 0.10, -- 击倒时镜头抖动的水平位移峰值，studs
		CameraVerticalScale = 0.5, -- 命中镜头抖动的垂直位移相对水平位移的倍率
		CameraRollScale = 0.5, -- 命中镜头抖动的横滚角相对俯仰角幅值的倍率
		CameraFrequency = 32, -- 镜头抖动余弦曲线的角频率，弧度/秒
		PushDistance = 1.03, -- 普通击退的最大水平路程（stud），沿用开放街道实测中值
	},
	Headshot = { -- 武器爆头/暴击判定与表现反馈参数
		FallbackTopRatio = 0.25, -- 无独立 Head 部件怪物以模型顶部多少比例作为头部判定区（0～1）
		ClientHeadEdgeBuffer = 0.28, -- 客户端准星射线擦过头部边缘时的球形宽容缓冲半径，studs
		HeadRadiusScale = 0.55, -- 根据 Head 部件最大边长计算头部基础判定球半径的比例系数（0～1）
		MinHeadRadius = 0.55, -- 头部基础判定球最小半径下限，studs
		ServerHeadRadiusTolerance = 3.2, -- 服务端校验白膜 NPC 头部命中的球形距离容差，studs
		ServerMonsterHeadMargin = 2.2, -- 服务端校验恐怖怪物头部命中的 Y 轴下方容差，studs
		HitmarkerColor = Color3.fromRGB(255, 52, 52), -- 爆头命中时准星 Hitmarker 的高亮红色
		HitmarkerStartScale = 2.7, -- 爆头命中时准星 Hitmarker 弹跳动画起始缩放倍率
		SoundPitch = 1.38, -- 爆头命中反馈音效相对基础命中音效的音调倍率（PlaybackSpeed）
	},
	DamagePopup = { -- 冒险岛风格伤害漂屏 UI 表现与对象池参数
		MaxDisplayDistance = 90, -- 全局伤害漂屏最大显示距离，超过此距离不生成，studs
		PoolSize = 48, -- 伤害漂屏对象池预克隆容量上限，个
		DurationSeconds = 0.85, -- 单条伤害漂屏总存活时长，秒
		PopInSeconds = 0.14, -- 伤害漂屏弹出放大回弹阶段时长，秒
		FadeStartRatio = 0.58, -- 开始渐隐透明的生命周期比例（0～1）
		FloatDistance = 62, -- 单条漂屏在生命周期内向上漂浮的设计像素距离，px（基于 1920×1080 画布）
		StackOffsetY = 36, -- 同一目标连续受击时旧漂屏向上错层推高的步进像素，px
		StackWindowSeconds = 0.45, -- 同一目标归入连击垂直堆叠的时间窗，秒
		HorizontalJitter = 16, -- 新生成漂屏相对受击投影中心的水平随机抖动半径，px
		NormalScale = 1.2, -- 普通伤害漂屏基准缩放倍率
		HeadshotScale = 1.85, -- 爆头/暴击伤害漂屏放大倍率
		DotScale = 0.82, -- 燃烧 DOT/连锁闪电等持续元素伤害漂屏缩放倍率
		RemoteScale = 0.9, -- 非本地玩家来源伤害漂屏缩放倍率
		RemoteTransparencyOffset = 0.2, -- 非本地玩家来源伤害漂屏额外透明度偏移（0～1）
		MinDistanceScale = 0.78, -- 在最大显示距离处伤害漂屏的最小缩放下限（近大远小）
		WorldOffsetY = 0.35, -- 伤害漂屏相对受击世界坐标的初始垂直上抬偏移，studs
		SafeMinXRatio = 0.08, -- 伤害漂屏在 1920×1080 画布内的水平左边界安全比例（0～1）
		SafeMaxXRatio = 0.92, -- 伤害漂屏在 1920×1080 画布内的水平右边界安全比例（0～1）
		SafeMinYRatio = 0.15, -- 伤害漂屏在 1920×1080 画布内的垂直上边界安全比例（0～1）
		SafeMaxYRatio = 0.78, -- 伤害漂屏在 1920×1080 画布内的垂直下边界安全比例（0～1），避开底部快捷栏
	},
}

-- ============================================================================
-- 5. Npc（街道白膜生成、运动、RVO 避障与面部表情）
-- ============================================================================
GameConfig.Npc = {
	Social = {
		WalkPairEnabled = false, -- 白天交谈后结伴试验，默认关闭，须先通过拥堵与性能验收
		WalkPairChance = 0.25, -- 交谈结束后结伴概率，默认 0.25，范围 0～1
		ChainEnabled = false, -- 连续交互试验，默认关闭，单次驻足至多追加一次
		ChatChance = 0.22, -- 每次相遇聊天概率，默认 0.22，范围 0～1
		WaveGreetChance = 0.30, -- 迎面挥手概率，默认 0.30，与聊天概率之和不超过 1
		ChatSearchRadius = 9, -- 相遇半径，默认 9 studs，不低于 4
		ChatPairCooldown = 14, -- 个人社交冷却时间，默认 14 秒，非负
	},
	Reaction = {
		ImmediatePanicDistance = 8, -- 立即撤离上限，默认 8 studs，不超过恐慌半径
		WitnessRadius = 14, -- 路过倒地者的观察半径，默认 14 studs，大于立即撤离范围
		ObserveRadius = 24, -- 远观距离上限，默认 24 studs，大于恐慌半径
	},
	NightMood = {
		WalkSpeedScale = 0.8, -- 夜间僵尸漫步速度倍率，贴合蹒跚步态，逃跑速度不受影响
		PoiChanceScale = 0, -- 夜间暂停白天人类兴趣点抽取，范围 0～1
		PanicRadiusScale = 1, -- 夜间恐慌半径倍率，默认 1，正数
		ZombieIdleKeys = { "ZombieIdle1", "ZombieIdle2", "ZombieIdle3" }, -- 夜间白膜按个体哈希分配的僵尸待机动画键列表
		ZombieWalkKeys = { "ZombieWalk1", "ZombieWalk2", "ZombieWalk3" }, -- 夜间白膜按个体哈希分配的僵尸行走动画键列表
		ZombieRunKey = "ZombieRun1", -- 夜间白膜受惊逃跑使用的僵尸狂奔动画键
	},
	Speech = {
		MaxActiveBubbles = 4, -- 每客户端可见总数上限，默认 4 个
		MaxAmbientBubbles = 2, -- 日常气泡上限，默认 2 个，不超过总量
		IncidentMaxSpeakers = 2, -- 单次事件旁观者发言上限，默认 2 人
		AmbientCooldownMin = 15, -- 日常发言冷却下限，默认 15 秒，正数
		AmbientCooldownMax = 25, -- 日常发言冷却上限，默认 25 秒，不低于下限
		AmbientRange = 35, -- 日常最远显示距离，默认 35 studs，大于淡出起点
		EventRange = 42, -- 事件最远显示距离，默认 42 studs，大于淡出起点
		FadeStart = 30, -- 开始淡出距离，默认 30 studs，非负
		AmbientSeconds = 2.2, -- 日常显示秒数，默认 2.2，范围 1.8～2.5
		EventSeconds = 1.4, -- 事件显示秒数，默认 1.4，范围 1～1.6
	},
	PaintSpeech = {
		Enabled = true, -- 是否启用画符过程布偶说话气泡与低语音效反馈
		SoundTemplateName = "PaintWhisper", -- 唯一音频来源模板名（对应 ReplicatedStorage.Sounds.Painting.PaintWhisper，资产 ID 与基准音量均以该实例为准）
		BystanderBubbleRange = 28, -- 附近旁观队友可见画符气泡的最远距离，单位 studs
		BystanderSoundRange = 14, -- 附近旁观队友可听到画符低语音效的最远距离，单位 studs
		BubbleWorldOffset = Vector3.new(0, 1.55, 0), -- 气泡相对布偶 Head 的世界空间偏移，单位 studs（不随翻面倒置）
		OperatorBubbleWorldOffset = Vector3.new(0, 0.82, -0.15), -- 画符操作者视角下气泡相对布偶 Head 的世界空间偏移，单位 studs（压低贴近额头上方，避开顶部提示文字）
		OperatorBubbleScale = 0.72, -- 画符操作者视角下台词气泡的缩放倍率（适度缩小留出顶部提示空间）
		RepeatCooldownSeconds = 3.5, -- 同阶段内持续涂画再次触发台词的冷却时长，单位秒
		BystanderActiveWindowSeconds = 1.6, -- 旁观者端判定画符进度活跃增长的时间窗口，单位秒
		BubbleHoldSeconds = 2.2, -- 常规台词气泡保持显示的时长，单位秒
		SilentBubbleHoldSeconds = 2.6, -- 最终「......」无声气泡保持显示的时长，单位秒
		FadeOutSeconds = 0.35, -- 气泡收尾淡出时长，单位秒
		PopInSeconds = 0.12, -- 气泡弹出缩放过渡时长，单位秒
		Stages = { -- 按画符进度（0～1）升序排列的 4 档渐弱说话配置
			{
				minProgress = 0, -- 阶段 1 起始进度（0%～33.3%，对应 Painting 表情）
				volumeScale = 1.0, -- 音频音量倍率，0～1
				playbackSpeed = 1.05, -- 音频播放速率/音高倍率，正数
				baseFade = 0.0, -- 气泡基础透明衰减（0 最清晰，1 全透明）
				silent = false, -- 是否进入无声封口阶段
				textIds = { "PaintBubbleStage1_1", "PaintBubbleStage1_2", "PaintBubbleStage1_3", "PaintBubbleStage1_4" }, -- 阶段 1 候选台词 TextId 列表
			},
			{
				minProgress = 1 / 3, -- 阶段 2 起始进度（33.3%～66.7%，对应 PaintingPanic 表情）
				volumeScale = 0.68, -- 音量略降
				playbackSpeed = 0.9, -- 音调略低
				baseFade = 0.08, -- 气泡轻微变淡
				silent = false, -- 尚未封口
				textIds = { "PaintBubbleStage2_1", "PaintBubbleStage2_2", "PaintBubbleStage2_3", "PaintBubbleStage2_4" }, -- 阶段 2 候选台词 TextId 列表
			},
			{
				minProgress = 2 / 3, -- 阶段 3 起始进度（66.7%～85%，对应 PaintingNumb 表情初段）
				volumeScale = 0.32, -- 极低音量
				playbackSpeed = 0.76, -- 更低沉虚弱
				baseFade = 0.25, -- 气泡明显变淡
				silent = false, -- 尚未封口
				textIds = { "PaintBubbleStage3_1", "PaintBubbleStage3_2", "PaintBubbleStage3_3", "PaintBubbleStage3_4" }, -- 阶段 3 候选台词 TextId 列表
			},
			{
				minProgress = 0.85, -- 阶段 4 起始进度（85%～100%，只冒「......」并彻底无声）
				volumeScale = 0, -- 彻底静音
				playbackSpeed = 0.7, -- 静音占位速率
				baseFade = 0.42, -- 气泡偏淡虚弱
				silent = true, -- 显示完本次「......」后本次画符彻底封口不再说话
				textIds = { "PaintBubbleSilent" }, -- 阶段 4 无声省略号 TextId 列表
			},
		},
	},
	Behavior = {
		IdleActionChance = 0.35, -- 普通节点动作概率，默认 0.35，范围 0～1
		SitMinSeconds = 5, -- 就坐下限，默认 5 秒，正数
		SitMaxSeconds = 9, -- 就坐上限，默认 9 秒，不小于下限
		LeanMinSeconds = 4, -- 靠墙下限，默认 4 秒，正数
		LeanMaxSeconds = 7.5, -- 靠墙上限，默认 7.5 秒，不小于下限
		LookPlayerMaxDistance = 12, -- 侧目视距上限，默认 12 studs，正数
	},
	Injury = {
		CowerEnabled = false, -- 受阻护头独立试验，默认关闭，开启后每次逃跑至多一次
		LimpHpRatio = 0.45, -- 剩余生命比例不高于此值时护腰，默认 0.45，范围 (0,1)
		LimpSpeedScale = 1, -- 瘸腿逃跑速度倍率，默认 1 不减速，独立试验 0.90～0.95
		SurpriseExtraStaggerSeconds = 0, -- 惊起附加硬直秒数，默认 0，试验上限 0.15
		FleeGlanceIntervalMin = 1.2, -- 回头周期下限秒数，默认 1.2，大于动作时长
		FleeGlanceIntervalMax = 2, -- 回头周期上限秒数，默认 2，不小于下限
	},
	Street = {
		MaximumBodies = 60, -- 同服身体总量保护，避免反复丢弃后无限堆积
		Population = 18, -- 街道闲逛或晕倒的目标总数上限，人
		MinPopulation = 4, -- 街道闲逛或晕倒的目标总数下限（开服无人或单人初始 1 级且无打手时的保底数量），人，不大于 Population
		DynamicBaseCount = 2.0, -- 动态街道人数公式的基础底数（与所有在线玩家、已解锁打手能力贡献相加），人，非负
		PlayerBaseWeight = 2.0, -- 每名在线玩家在武器 1 级且搬运 1 级时的基础街道人数贡献，人/玩家，非负
		PlayerWeaponStep = 0.6, -- 每名在线玩家武器每提升 1 级（超出 1 级部分）额外增加的街道人数贡献，人/级，非负
		PlayerCarryStep = 0.4, -- 每名在线玩家搬运工具每提升 1 级（超出 1 级部分）额外增加的街道人数贡献，人/级，非负
		BruteBaseWeight = 2.5, -- 每名已解锁打手在武器 1 级且搬运 1 级时的基础街道人数贡献（全天候自动作业略高于玩家），人/打手，非负
		BruteWeaponStep = 0.8, -- 每名已解锁打手武器每提升 1 级（超出 1 级部分）额外增加的街道人数贡献，人/级，非负
		BruteCarryStep = 0.575, -- 每名已解锁打手搬运工具每提升 1 级（超出 1 级部分）额外增加的街道人数贡献，人/级，非负
		CityPopulationMax = 10000, -- 城市初始人口总数（仅作一楼 HUD 氛围计数，每击晕一名街道白膜减少 1，最低为 0，每局重置回满）
		SpawnInterval = 1.4, -- 捕获或离场后从通道补充的间隔，秒
		InitialStreetCount = 7, -- 开局或重置时直接预铺在街道上行走的白膜数量，其余名额从东西两侧通道陆续走出
		StrollStopsMin = 1, -- 白膜进街后触发离场前至少完成的闲逛或橱窗驻足次数
		StrollStopsMax = 3, -- 白膜进街后触发离场前至多完成的闲逛或橱窗驻足次数
		TunnelSpawnZMargin = 4.0, -- 通道内生成与离场采样点距通道南北侧墙的横向安全边距，studs
		TunnelExitArriveRadius = 2.6, -- 白膜进入离场通道内部后触发销毁回收的判定半径，studs
		TunnelDespawnTimeout = 18.0, -- 白膜处于进出通道阶段卡住时的超时保护时长，秒
		StunHits = 3, -- 累计命中击晕次数，无自动苏醒
		StunImpulseSpeed = 3, -- 最后一击的受控水平倒地冲量，studs/s
		SpawnIntervalJitter = 0.30, -- 通道补充间隔的随机抖动比例（±30%），避免行人按固定节拍排队走出
		TunnelFadeShadowColor = Color3.fromRGB(10, 11, 16), -- 白膜步入通道暗影区时的目标压暗剪影色
		TunnelFadeMouthPadding = 2.0, -- 通道口外侧提前开始暗影压暗过渡的距离，studs
		TunnelFadeDeepMargin = 0.6, -- 通道深处提前完成完全渐隐距生成/销毁点的余量，studs
		TunnelShadowEndRatio = 0.58, -- 通道深度归一化区间内完成剪影压暗的终点比例，0～1
		TunnelAlphaStartRatio = 0.32, -- 通道深度归一化区间内开始透明渐隐的起点比例，0～1
		TunnelAlphaEndRatio = 0.94, -- 通道深度归一化区间内完成完全透明的终点比例，0～1
	},
	Movement = {
		StrollSpeed = 4.5, -- 街道白膜平时闲逛的移动速度，studs/s
		FleeSpeed = 6.5, -- 白膜受击后的逃跑速度，studs/秒
		FleeDuration = 4.5, -- 受击僵直结束后持续逃跑的时长，秒
		FleeReplanSeconds = 0.3, -- 逃跑时重新规划逃跑目标的间隔，秒
		LookAroundChance = 0.45, -- 满足驻足条件时选择环顾的概率，0～1
		LookAroundDurationMin = 1.5, -- 随机环顾时长下限，秒，≤上限
		LookAroundDurationMax = 3.0, -- 随机环顾时长上限，秒，≥下限
		WalkEnterSpeed = 0.65, -- 从待机切入行走的速度阈值，studs/s，应高于退出阈值
		WalkExitSpeed = 0.25, -- 从行走回到待机的速度阈值，studs/s，应低于进入阈值以避免低速抖动
		MotionFadeSeconds = 0.16, -- 白膜待机、行走和跑步动画切换的淡入淡出时长，秒
		HitPushSeconds = 0.12, -- 普通受击的物理击退时长，秒
		HitStaggerSeconds = 0.8, -- 从命中到开始逃跑的僵直时长，秒，用于保留补击窗口
		HitStaggerFade = 0.08, -- 白膜受击僵直动画淡入淡出时长，秒
		StrollSpeedVariance = 0.12, -- 街道白膜个体步行速度随机浮动比例（±12%），消除同速齐步机械感
		TunnelExitGlanceChance = 0.45, -- 白膜走出通道进入街道时偶发边走边微张望的概率，0～1
		TunnelExitGlanceDuration = 1.44, -- 边走边微张望的单次左右轻转完整时长，秒
	},
	Rvo = {
		Radius = 1.8, -- 街道白膜在 RVO 避障模拟中的水平占位半径，studs
		TimeHorizon = 1.6, -- RVO 预测与其他角色及障碍冲突的时间范围，秒
		MaxNeighbours = 10, -- 每个 RVO 代理计算避让时考虑的邻居数上限
		SymmetryBias = 0.15, -- RVO 对称相遇时打破僵持的转向偏置角，弧度
		DynamicObstacleRadius = 2.0, -- 街道 RVO 中玩家及自动化角色的动态障碍代理半径，studs
		DownedBodyRadius = 2.2, -- 街道倒地白膜在 RVO 中的障碍代理半径，studs
		TargetMinSpacing = 7.0, -- 挑选闲逛目标时与其他目标保持的优选间距，studs
		TargetCandidateCount = 10, -- 每次寻找闲逛目标位置的候选采样数
		StrollMinDistance = 12.0, -- 挑选闲逛目标时希望角色至少移动的距离，studs
		PoiChance = 0.30, -- 选取新闲逛目标时尝试前往街道兴趣点的概率，0～1
		PoiDurationMin = 2.5, -- 到达兴趣点后随机驻足时长下限，秒，≤上限
		PoiDurationMax = 4.5, -- 到达兴趣点后随机驻足时长上限，秒，≥下限
		PoiCooldownSeconds = 10.0, -- 街道兴趣点释放后再次可被选中的冷却时长，秒
		PanicRadius = 16.0, -- 受击或倒地事件惊扰附近白膜的范围半径，studs
		PanicSpeed = 11.0, -- 被附近事件惊扰时的逃跑速度，studs/s
		PanicDurationMin = 1.2, -- 随机惊慌逃跑时长下限，秒，≤上限
		PanicDurationMax = 3.0, -- 随机惊慌逃跑时长上限，秒，≥下限
		StuckSeconds = 1.2, -- 持续移动受阻后判定为卡住并重新选路的时间阈值，秒
		CrowdStepInterval = 0.05, -- 街道人群 RVO 模拟的更新步长，秒
	},
	Face = {
		HitSeconds = 0.6, -- 白膜 NPC 受击瞬间痛苦表情持续时长，秒
		TransitionSeconds = 0.3, -- 白膜表情切换交叉淡入淡出时长，秒
		TremorSeconds = 0.24, -- 白膜绘画表情切换时 FaceShell 自身微颤时长，秒
		TremorOffset = 0.022, -- 白膜绘画表情切换时 FaceShell 局部偏移幅值，studs
		TremorRoll = 0.08, -- 白膜绘画表情切换时 FaceShell 局部滚转幅值，弧度
		StreetSwitchInterval = 8.0, -- 游街正常状态下检查偶发切换表情的时间片间隔，秒（≤0 表示不切换）
		StreetSwitchChance = 0.45, -- 每次到达游街时间片时触发切换为其他表情的概率，0～1
		StreetNormalKeys = { "Normal", "Smug", "Sleepy", "Derpy", "SideEye", "Whistle", "Pout", "Happy" }, -- 游街正常状态可用的表情键列表（对应 Textures 中的键）
		NightMonsterKeys = { "NightMonster1", "NightMonster2", "NightMonster3" }, -- 夜间（Night/DawnBlocked）街道白膜按个体哈希分配的怪物脸键列表
		PaintingThresholds = { -- 绘画进度对应的表情阶段阈值（0~1，按序递增）
			Panic = 1 / 3, -- ≥ 33.3% 切换为惊恐慌张
			Numb = 2 / 3, -- ≥ 66.7% 切换为彻底生无可恋
		},
		Textures = { -- 街道白膜各表现状态使用的面部纹理资产 URI
			Normal = "rbxassetid://78350979935544", -- 正常闲逛或待机时的面部纹理（基准开心大笑）
			Smug = "rbxassetid://101514610537453", -- 游街正常状态：得意坏笑面部纹理
			Sleepy = "rbxassetid://132341341395716", -- 游街正常状态：犯困半睁眼面部纹理
			Derpy = "rbxassetid://134500248547921", -- 游街正常状态：呆萌斗鸡眼面部纹理
			SideEye = "rbxassetid://102797684333749", -- 游街正常状态：斜眼怀疑面部纹理
			Whistle = "rbxassetid://120952961856182", -- 游街正常状态：吹口哨面部纹理
			Pout = "rbxassetid://88387712685815", -- 游街正常状态：委屈撇嘴面部纹理
			Happy = "rbxassetid://123454667477452", -- 游街正常状态：元气眯眼笑面部纹理
			Panic = "rbxassetid://139784704663645", -- 惊慌或逃跑时的面部纹理
			Hit = "rbxassetid://109580485818132", -- 受击时的面部纹理
			Stunned = "rbxassetid://77684885960227", -- 昏倒时的面部纹理
			Painting = "rbxassetid://83467318617114", -- 画符阶段 1（0%~33%）惊恐慌张的面部纹理
			PaintingPanic = "rbxassetid://1102142750", -- 画符阶段 2（33%~66%）Very scary face 面部纹理（Decal 1102142751）
			PaintingNumb = "rbxassetid://192267375", -- 画符阶段 3（66%~100%及画完）Horror.Monster.Face 面部纹理（Decal 192267376）
			NightMonster1 = "rbxassetid://991219543", -- 夜间怪物表情 1：zombie face 纹理（Decal 991219580）
			NightMonster2 = "rbxassetid://9266180131", -- 夜间怪物表情 2：Void Zombie Face 纹理（Decal 9266180374）
			NightMonster3 = "rbxassetid://4925827421", -- 夜间怪物表情 3：zombie face 纹理（Decal 4925827430）
		},
	},
	Gait = {
		Enabled = true, -- 是否启用 S1 多步态区分与按步态速度插值，关闭时回退旧单一 Walk 与随机倍率
		CrossFadeSeconds = 0.2, -- 切换日常主步态动画轨道时的交叉淡入淡出时长，秒，正数
		MinPlaybackRate = 0.45, -- 日常主步态动画播放速率下限，防止极慢行或减速时动画冻结
		MaxPlaybackRate = 1.55, -- 日常主步态动画播放速率上限，防止步频过快失真
		NaturalWeight = 50, -- 表现幅度“自然”档抽取权重，默认 50%
		ExpressiveWeight = 35, -- 表现幅度“性格明显”档抽取权重，默认 35%
		ExaggeratedWeight = 15, -- 表现幅度“夸张”档抽取权重，默认 15%
	},
	Trip = {
		Enabled = true, -- 是否启用 S1 出行目的、性格路线偏好与温和超越避让
		MaxDurationSeconds = 55, -- 单名路人进街后完整行程截止时长，秒，超时跳过剩余目的直接离场
		MaxRetries = 3, -- 选路或到达节点连续失败/超时重试上限，达到后直接离场禁止反复折返
		OvertakeCheckDistance = 6.5, -- 检测前方同向慢行者的前瞻距离上限，studs
		OvertakeSpeedDelta = 0.8, -- 触发侧向超越所需的最小速度差（自身速度 - 前方速度），studs/s
		OvertakeLateralOffset = 2.4, -- 尝试超越前方慢行者时向侧方偏移的横向距离，studs
		YieldSideHoldSeconds = 2.2, -- 选定超越或避让侧向后保持同一侧的时长，秒，避免左右摇摆
	},
	Memory = {
		Enabled = true, -- 是否启用 S3 按玩家区分的短期记忆与个人空间反应（仅视觉与情绪反应，绝不加速或触发二次惊逃）
		BlockMinSeconds = 3.0, -- 被玩家挡路后的短期记忆时长下限，秒
		BlockMaxSeconds = 5.0, -- 被玩家挡路后的短期记忆时长上限，秒，不小于下限
		WeaponNearMinSeconds = 3.0, -- 玩家持武器靠近时的短期记忆时长下限，秒
		WeaponNearMaxSeconds = 6.0, -- 玩家持武器靠近时的短期记忆时长上限，秒，不小于下限
		CarryNearMinSeconds = 5.0, -- 玩家扛人经过时的短期记忆时长下限，秒
		CarryNearMaxSeconds = 8.0, -- 玩家扛人经过时的短期记忆时长上限，秒，不小于下限
		WitnessHitMinSeconds = 10.0, -- 目击可信玩家攻击他人的短期记忆时长下限，秒
		WitnessHitMaxSeconds = 15.0, -- 目击可信玩家攻击他人的短期记忆时长上限，秒，不小于下限
		DirectHitMinSeconds = 15.0, -- 被可信玩家直接攻击后的短期记忆时长下限，秒
		DirectHitMaxSeconds = 25.0, -- 被可信玩家直接攻击后的短期记忆时长上限，秒，不小于下限
		PersonalSpaceRadius = 4.2, -- 普通个人空间感知半径，studs
		BlockDistance = 3.6, -- 行走时判定前方玩家挡路的距离上限，studs
		BlockCooldownSeconds = 1.6, -- 同一玩家反复挡路计次的最小间隔，秒，避免每帧累加挡路次数
		WeaponNoticeRadius = 11.0, -- 感知玩家持武器靠近的距离上限，studs
		CarryNoticeRadius = 14.0, -- 感知玩家扛人经过的距离上限，studs
		RecognizeRadius = 14.0, -- 认出记忆中玩家并触发回头/台词/警惕姿态的最大距离，studs
		RecognizeSayCooldownSeconds = 8.0, -- 同一路人因短期记忆触发认出台词的最小冷却间隔，秒
		YieldOffset = 2.0, -- 礼让或警惕时小幅侧向让道的横向偏移距离，studs（保持日常步速，不加速远离）
		YieldCooldownSeconds = 4.0, -- 触发小幅让道选点的冷却时间，秒，避免左右抖动
	},
	MicroEvents = {
		Enabled = true, -- 是否启用 S3 数据驱动无道具双人互动与小事件调度框架
		MaxActiveEvents = 1, -- 同时允许激活的小事件/双人微事件数量上限，硬约束为 1
		MaxParticipants = 2, -- 单个小事件/双人微事件参与人数上限，硬约束为 2
		MinDurationSeconds = 2.0, -- 单个小事件/双人微事件持续时长下限，秒
		MaxDurationSeconds = 6.0, -- 单个小事件/双人微事件持续时长上限，秒，不小于下限
		GlobalCooldownMin = 15.0, -- 全局小事件结束后的冷却时长下限，秒
		GlobalCooldownMax = 30.0, -- 全局小事件结束后的冷却时长上限，秒，不小于下限
		PersonalCooldownMin = 30.0, -- 参与者在事件结束后的个人冷却时长下限，秒
		PersonalCooldownMax = 60.0, -- 参与者在事件结束后的个人冷却时长上限，秒，不小于下限
		KindCooldownMin = 60.0, -- 同类小事件结束后的冷却时长下限，秒
		KindCooldownMax = 120.0, -- 同类小事件结束后的冷却时长上限，秒，不小于下限
		SearchRadius = 9.0, -- 触发站立双人互动与小事件的搜索半径，studs
		HandoffTimeoutSeconds = 6.0, -- 双人预订在途等待双方到位的超时时长，秒，超时则按代次释放并回退冷却
		ArriveRadius = 0.85, -- 双人预订到位交接的水平距离阈值，studs
		RetryBackoffSeconds = 4.0, -- 预订在途被打断或超时后的短暂重试退避，秒（避免下一帧立即重抢）
	},
}

-- ============================================================================
-- 6. Paint（画笔、机位、翻面、曲面纹理、同步网络与符文图腾）
-- ============================================================================
local brushRadius = 0.16 -- 与三款笔尖光斑的半径一致，单位为 studs
local paintCameraTilt = math.rad(35)

GameConfig.Paint = {
	Brush = {
		Radius = brushRadius, -- 笔迹物理半径，studs
		Target = 0.4, -- 旋转绘制时需完成的可涂表面面积比例，0～1
		FlatTarget = 0.6, -- 非旋转绘制的常规覆盖目标比例，0～1
		Grid = 8, -- 每个外露面划分为 8×8 个覆盖单元
		AssistProgress = 0.9, -- 达到完成进度的 90% 后立即提示缺口
		AssistIdleSeconds = 0, -- 达到提示进度后无需停笔等待，立即提示补画
		SliceHemisphereMinDot = -0.45, -- 旋转横截面允许落墨的镜头侧点积下限，-1～1，双端共用
		EllipsoidScale = 0.96, -- 旋转绘画 3D 椭圆体限制区域相对白膜半尺寸的缩放比例
		DrawMaxSpeedPixels = 550, -- 基准视口短边为 1080 像素时落笔绘画的画笔最大移动速度，像素/秒；不大于 0 时关闭限速
		DrawFollowResponse = 18, -- 落笔绘画时画笔向真实光标平滑追随的指数速率，1/秒；不大于 0 时不做额外指数阻尼
		DrawFreeFollowResponse = 28, -- 落笔但未命中未绘制符文（已画区域/非符文区/空白区）时向光标快速平滑追随的指数速率，1/秒；不大于 0 时直接对齐
		DeadzonePixels = 1.5, -- 基准视口短边为 1080 像素时的拖动死区半径，像素
		AngularSpeed = 10, -- 拖动旋转白膜的目标角速度上限，弧度/秒
		RotationResponse = 30, -- 旋转角速度向目标值收敛的指数速率，1/秒，应大于 0
		-- 推导值（勿手调，由 Radius 派生）：
		VisualWidth = brushRadius * 2, -- 显示与覆盖共用的笔刷直径，studs
		AssistTraceRadius = brushRadius * 1.8, -- 缺口轮廓的取样范围，不参与落墨或完成判定，studs
	},
	Camera = {
		Seconds = 0.22, -- 绘画镜头进入与离开机位的过渡时长，秒
		ExposureOffset = -0.5, -- 进入绘画机位时叠加到 Lighting.ExposureCompensation 的曝光偏移，离开时恢复
		LiePitch = math.pi / 2, -- 仰卧绕 X 轴的转角，面朝上、头朝世界 +Z
		Height = 10.5, -- 绘制镜头到台面锚点的距离，studs
		MediumBatchHeight = 13.5, -- 同时绘制 2～3 具白膜时相机到台面锚点的距离，studs
		LargeBatchHeight = 15.5, -- 同时绘制 4 具及以上白膜时相机到台面锚点的距离，studs
		Tilt = paintCameraTilt, -- 绘画相机相对正上方朝牌子一侧（世界 -Z）倾斜的角度，运行值为弧度
		Right = Vector3.new(-1, 0, 0), -- 画面右侧的世界朝向（脚在右、头在左）
		-- 推导值（勿手调，由 Tilt 派生）：
		Offset = Vector3.new(0, math.cos(paintCameraTilt), -math.sin(paintCameraTilt)), -- 相对台面锚点的单位偏移，再乘对应距离
		Up = Vector3.new(0, math.sin(paintCameraTilt), math.cos(paintCameraTilt)), -- 画面上方的世界朝向（台子远处、牌子在画面下方）
	},
	Flip = {
		RotationEnabled = false, -- 绘画台白膜旋转开关；关闭时保持仰卧躺平朝向不旋转
		PhysicsEnabled = false, -- 绘画台白膜物理开关；关闭时全身锚定固定身躯与四肢
		AutoFlipProgress = 0.5, -- 躺平绘制模式触发自动翻面的总进度阈值，0～1
		Seconds = 0.55, -- 自动翻面动画时长，秒
		LiftHeight = 0.85, -- 自动翻面过程中的垂直抬升峰值，studs
		FlySeconds = 1.2, -- 画完后飞向祭坛的时长，秒
		FlyHeight = 6, -- 飞向祭坛的弧线抬升，studs
	},
	Texture = {
		ActiveSize = 1024, -- 当前绘制对象的曲面纹理边长，像素，使用正整数
		ObserverSize = 512, -- 其余可见绘画对象的曲面纹理边长，像素，使用正整数
		ResidentLimit = 8, -- 客户端保留的曲面绘画纹理数量上限
		ViewDistance = 80, -- 非当前绘制对象的曲面纹理显示距离上限，studs
		RasterBudgetSeconds = 0.004, -- 非当前绘制对象每次推进曲面光栅化的时间预算，秒
		ActiveRasterBudgetSeconds = 0.010, -- 当前绘制对象每次推进曲面光栅化的时间预算，秒
		SurfacePixels = 128, -- 每 stud 的表面画布像素
	},
	Network = {
		BatchInterval = 0.08, -- 客户端笔迹上报间隔，秒
		StrokePointBudget = 2048, -- 单身体连续笔划点预算，覆盖数据独立保留
		PreviewPoolBudget = 256, -- 客户端绘画格子预览复用池最多保留的图像节点数
		LocalSegmentBudget = 8192, -- 单身体本地连续笔迹预算，直线合并后计数
		VisualBatchSize = 64, -- 单个笔迹显示数据包容纳的笔段上限，段
		VisualPacketsPerTick = 4, -- 客户端单次上传及服务端单次历史回放在让出执行前处理的数据包上限
		VisualPacketsPerSecond = 80, -- 服务端对单个绘画会话接收笔迹显示数据包的限额，包/秒
		VisualRetrySeconds = 1, -- 笔迹显示数据包未收到确认时的重发间隔，秒
		CoverageRetrySeconds = 0.25, -- 覆盖进度包未确认时的快速重发间隔，秒
		VisualSamplePixels = 3, -- 每帧屏幕路径补采样，不跟随网络频率
		VisualSamplesPerFrame = 256, -- 客户端逐帧补采样时允许的插值步数上限
		CoverageBatchSize = 128, -- 单个绘画覆盖进度数据包容纳的采样点上限，点
	},
	Rune = {
		GlyphCount = 3, -- AI 符文字形数量
		StampSpacing = 0.27, -- 连续拖动时的表面落印间距，studs
		StampSize = 0.38, -- 单枚符文标准落印宽度，studs
		MinScale = 0.38, -- 边缘处允许等比缩小的最小比例
		BaseColor = Color3.fromRGB(148, 36, 245), -- 符文普通状态浓郁魔力紫
		GlowColor = Color3.fromRGB(220, 70, 255), -- 激活态粉紫柔和外晕颜色
		CoreColor = Color3.fromRGB(255, 232, 255), -- 激活态亮白紫芯颜色
		CompleteTremorSeconds = 0.30, -- 100% 仪式身体微颤时长，秒
		CompleteTremorAmplitude = 0.045, -- 100% 仪式身体微颤幅度，studs
		CompleteSigilSeconds = 0.45, -- 100% 仪式桌面法阵亮起时长，秒
		CompleteBurstSeconds = 0.42, -- 100% 仪式胸口强光爆发时长，秒
		StrokeGlow = { -- 当前落笔点亮新符文时的炽热余晖保底配置（避免旧 RuneStudioData 弱参数覆盖）
			MinIntensity = 0.92, -- 落笔炽热余晖的最低峰值强度（0~1）
			MinSeconds = 0.48, -- 落笔炽热余晖的最低平滑冷却时长，秒
			SparkCount = 3, -- 笔尖点亮新符文时单次发射的 2D 锐利星芒数量（轻量防过曝）
			MoteCount = 1, -- 笔尖点亮新符文时单次发射的 2D 柔光微尘数量
		},
		FlowGlow = { -- 画符过程中已激活区域的径向流光反馈配置
			Enabled = true, -- 是否启用画符中已激活区域的持续流光特效
			SweepSeconds = 1.6, -- 单次流光从胸口扩散至四肢的扫掠时长，秒
			PauseSeconds = 0.4, -- 每次扫光结束后的呼吸停顿时长，秒（总周期 2.0 秒）
			BandWidth = 0.16, -- 流光波带宽度占径向总距离的比例（0~1）
			CoreRatio = 0.36, -- 高温亮芯占整个流光波带前段的比例（0~1）
			CoreIntensity = 0.92, -- 高温亮芯向炽亮色混合的峰值强度（0~1）
			TailIntensity = 0.85, -- 光尾向高饱和符文炽色混合的峰值强度（0~1）
			Fps = 30, -- 流光动画刷新频率，帧/秒
			MotesEnabled = true, -- 是否在流光波峰经过的已激活区域发射少量 2D 柔光微尘
			MoteIntervalSeconds = 0.14, -- 2D 流光微尘发射最小间隔，秒
		},
		RegionComplete = { -- 5 大区（躯干/左臂/右臂/左腿/右腿）局部画满时的反馈表现配置
			Enabled = true, -- 是否启用大区局部完成反馈表现
			PulseSeconds = 0.95, -- 大区达标炽光脉冲的总持续时长（含起势、驻留与冷却），秒
			PulseAttackSeconds = 0.14, -- 大区炽光脉冲起势亮起时长，秒
			PulseHoldSeconds = 0.24, -- 大区炽光脉冲峰值驻留时长，秒
			PulseIntensity = 1.0, -- 大区达标炽光脉冲的峰值强度（0~1）
			BurstSeconds = 0.68, -- 大区中心 3D 扩散光环的持续时长，秒
			BurstScale = 0.85, -- 大区 3D 光环相对 100% 整体完成爆发的尺寸倍率
			BurstSparks = 16, -- 大区达标瞬间发射的 2D 辐射星芒粒子数量
			HighlightSeconds = 0, -- 已移除发灰模型 Highlight 蒙版，由 2D 粒子爆发与贴图炽光脉冲承担表现（保留字段防外部引用报错）
			SoundName = "", -- 大区局部完成音效在 ReplicatedStorage.Sounds 下的模板名；留空时不播放局部完成音效，避免与整体完成音效重复
			SoundVolumeMultiplier = 0.62, -- 大区局部完成音效的音量倍率（低于 100% 整体完成）
			SoundPitchBase = 0.96, -- 第 1 个大区完成时的基础播放音高
			SoundPitchStep = 0.08, -- 每多完成 1 个大区递增的播放音高步进（第 1~5 区：0.96~1.28）
		},
		-- 图腾 ID 与烘焙位图的键一致；启用开关只影响新批次随机抽取。
		Totems = { -- 画符图腾目录及手动模式的选择规则
			randomEnabled = true, -- 手动画符首次开画从启用的图腾随机抽取；关闭时使用默认图腾
			defaultId = "DemonCrest", -- 固定模式、自动化产线及缺省图腾 ID
			entries = { -- 全部可按 ID 查询的图腾，条目 ID 必须唯一（默认 threshold=0.9 / partMin=0.85）
				MakeRuneTotemEntry("DemonCrest", "rbxassetid://120539253290003", Color3.fromRGB(158, 34, 255)), -- 恶魔纹章（默认紫色主图腾）
				MakeRuneTotemEntry("AlchemyArray", "rbxassetid://85744287117799", Color3.fromRGB(245, 152, 12)), -- 炼金法阵（金橙）
				MakeRuneTotemEntry("BeastSoul", "rbxassetid://92299076532527", Color3.fromRGB(178, 40, 255)), -- 兽魂印记（紫罗兰）
				MakeRuneTotemEntry("BloodOath", "rbxassetid://113608417244845", Color3.fromRGB(250, 22, 110)), -- 血誓契约（玫红）
				MakeRuneTotemEntry("ContractEye", "rbxassetid://91341921325843", Color3.fromRGB(238, 56, 44)), -- 契约之眼（赤红）
				MakeRuneTotemEntry("LunarEclipse", "rbxassetid://125288878022924", Color3.fromRGB(15, 184, 255)), -- 月蚀圣痕（冰蓝）
				MakeRuneTotemEntry("OtherworldlyPupil", "rbxassetid://83477452391723", Color3.fromRGB(250, 158, 14)), -- 异界魔瞳（琥珀金）
				MakeRuneTotemEntry("TriPhaseRitual", "rbxassetid://130599606887093", Color3.fromRGB(156, 46, 255)), -- 三相仪式（深紫）
				MakeRuneTotemEntry("VortexCurse", "rbxassetid://116971841625958", Color3.fromRGB(18, 152, 255)), -- 涡流咒印（湛蓝）
				MakeRuneTotemEntry("WatcherMark", "rbxassetid://108330348189988", Color3.fromRGB(255, 51, 16)), -- 凝视印记（赤橙）
			} :: { RuneTotemEntry },
		},
	},
}

-- ============================================================================
-- 7. Processing（祭坛转化与容器展示上限）
-- ============================================================================
GameConfig.Processing = {
	Altar = {
		ConversionSeconds = 8, -- 单具身体转化时间，秒
		ClimaxSeconds = 1.5, -- 炉口聚能收束时长，秒
		StrokeHighlight = Color3.fromRGB(255, 28, 198), -- 已画笔迹在完成闪烁及献祭中加亮到的高饱和霓虹品红
	},
	Storage = {
		PoolCapacity = 8, -- 投掷落点参考的存放池基准容量（存放池逻辑容量无限，ThrowArc 仍使用该值作落点参考）
		PoolVisibleLimit = 22, -- 存放池可见白膜实体上限，超出部分落地融入后转为逻辑计数
		ChuteVisibleLimit = 14, -- 快速通道落料区可见白膜实体上限，超出部分落地融入后转为逻辑计数
		KinematicCageEnabled = true, -- 存放池与落料区纯运动学堆叠与客户端四肢弹簧开关
		InitialPoolBodyCount = 1, -- 开局与全灭/重开重置时默认放置在存放池中的白膜数量（0 表示不预置）
		InitialPoolBodyQuality = 1, -- 开局与重置时默认放入存放池的白膜品质 ID（对应 WhiteBodyData，1 = Normal 普通白膜）
	},
}

-- ============================================================================
-- 8. Automation（自动化产线、解锁底盘与 AI 员工）
-- ============================================================================
GameConfig.Automation = {
	Line = {
		RuneSeconds = 2.0, -- A03 自动符文台单具画符节拍，秒
		ChuteSettleSpeed = 3.0, -- 落料池判定落稳的速度上限，studs/s
		ChuteDwellSeconds = 0.65, -- 落稳后在落料池停留展示的最短时长，秒
		ChuteMaxSettleWaitSeconds = 2.0, -- 落料池防堆叠卡死的兜底等待上限，秒
		RuneIntakeSeconds = 0.50, -- 落料池滑入绘画床的牵引过渡时长（包含在 2.0s 周期前段），秒
		IntakeQueueLimit = 2, -- 轨道 1 平段进料排队槽位数
		IntakeEntrySeconds = 0.35, -- 落料池低弧落入轨道 1 平段的过渡时长，秒
		IntakeShiftSeconds = 0.30, -- 轨道 1 平段排队前移补位的滑移时长，秒
		RampToOutputSeconds = 0.85, -- 绘画床沿斜坡爬升至摆放平台的过渡时长，秒
		OutputShiftSeconds = 0.30, -- 摆放平台排队前移补位的滑移时长，秒
		TransferToPassSeconds = 1.0, -- 白膜从符文出料垫移到通过装置的过渡时长，秒
		TransferAlignSeconds = 0.3, -- 通过装置上的白膜原地对齐入炉方向的时长，秒
		TransferLightSeconds = 0.35, -- 通过装置检测灯亮起的时长，秒
		TransferLightBrightness = 1.6, -- 通过装置检测灯的亮度属性值
		TransferLightRange = 9.0, -- 柔化后的检测灯照射半径，studs
		TransferLightColor = Color3.fromRGB(165, 110, 255), -- 柔化后的检测灯霓虹紫色调
		TransferToFurnaceSeconds = 0.9, -- 白膜从通过装置移到炼化炉内的过渡时长，秒
		SmelterSeconds = 2.5, -- A04 自动炼化台单具炼化节拍，秒
		SoundMaxDistance = 48, -- 自动化空间音效触发距离上限，studs
		QueueVisibleLimit = 6, -- 自动线符文出料垫场景实体渲染上限（FastChuteLanding 已取消渲染上限）
	},
	UnlockPad = {
		TriggerRadius = 2.4, -- 踩踏解锁底盘水平判定半径，studs
		HeightTolerance = 5.5, -- 踩踏解锁底盘垂直高度容差，studs
	},
	Brute = {
		WalkSpeed = 8, -- A01/A02 地狱打手巡逻与搬运移动速度，studs/s
		PickupRange = 3.2, -- A01/A02 地狱打手靠近至可伸手拾取白膜的距离，studs
		LiftDuration = 0.62, -- A01/A02 地狱打手俯身提起白膜并落肩的过渡时长，秒
		DropDuration = 0.3, -- A01/A02 地狱打手向快速通道井口投料时长，秒
		PickupCooldownSeconds = 4.5, -- A01/A02 地狱打手每次拾取白膜后原地冷却休息的时长，秒（<=0 时关闭冷却）
	},
	Clerk = {
		WalkSpeed = 8, -- A05 自动售货员搬运移动速度，studs/s
		PickupRange = 4.0, -- A05 自动售货员在自动药水架取货距离，studs
		SubmitRange = 5.0, -- A05 自动售货员在召唤法阵提交距离，studs
	},
	Navigation = {
		ClerkAgentRadius = 2.4, -- A05 自动售货员寻路与宽体直线检测半径，studs（外包盒宽 3.76，预留余量避免擦碰 PersonalShop 等障碍）
		ClerkAgentHeight = 4.0, -- A05 自动售货员寻路代理高度，studs
		BruteAgentRadius = 2.2, -- A01/A02 地狱打手寻路与宽体直线检测半径，studs（外包盒宽 4.0）
		BruteAgentHeight = 5.0, -- A01/A02 地狱打手寻路代理高度，studs
		WaypointSpacing = 4.0, -- PathfindingService 生成寻路路点的采样间距，studs
		WaypointReachDistance = 0.6, -- 判定到达中间寻路路点的水平距离阈值，studs
		LosCheckHeight = 2.2, -- 宽体直线无遮挡检测相对地面的抬升高度，studs
		BruteRepathInterval = 0.65, -- 地狱打手追击动态目标时的最短重算路径间隔，秒
		BruteRepathTargetShift = 4.5, -- 目标水平位移超过该距离时触发地狱打手重算路径，studs
		BruteUnreachableCooldown = 4.0, -- 地狱打手判定街头目标不可达后的冷却跳过时长，秒
		FallbackDirectAfterFailures = 3, -- A05 或打手回槽/归位连续算路失败达到此次数后回退直线兜底，防止产线死锁
		RetryIntervalSeconds = 1.0, -- 寻路失败后的重算重试间隔，秒
		ClerkCatchUpTrailSpacing = 1.8, -- A05 客户端取货动画期间记录服务端轨迹点的最小间距，studs
	},
	FastChuteDoor = {
		OpenDurationSeconds = 1.6, -- 快速通道解锁时面馆卷帘门向上卷收的过渡时长，秒
		OpenRemainingHeight = 0.8, -- 卷帘门完全卷起后在顶部门楣处保留的门板余边高度，studs
		OpenSoundName = "FastChuteDoorOpen", -- 卷帘门开启时在门体位置播放的 3D 空间音效模板名（位于 ReplicatedStorage.Sounds）
		OpenSoundVolumeMultiplier = 1.0, -- 卷帘门开启音效的播放音量倍率
		OpenSoundMaxDistance = 72, -- 触发卷帘门开启 3D 空间音效的最大玩家听觉距离，studs
	},
	AgentRootHeight = 3.01, -- R15 AI 代理根节点相对地面的标准站立高度，studs
}

-- ============================================================================
-- 9. Horror（昼夜循环、夜间互斥事件、三类怪物与复活团灭）
-- ============================================================================
-- 策划便捷时刻换算：将「时, 分」转为 0~24 小时小数（例如 ClockHM(22, 45) = 22.75）
local function ClockHM(hour: number, minute: number): number
	return (hour + minute / 60) % 24
end

GameConfig.Horror = {
	Cycle = {
		InitialPhase = "Day", -- 新开局及团灭重开后的初始阶段（"Day" | "Night"）
		DayDuration = 420, -- 白天现实持续时长，秒（默认 7 分钟 = 420 秒）
		NightDuration = 180, -- 黑夜现实基础持续时长，秒（默认 3 分钟 = 180 秒）
		DayStartClock = ClockHM(6, 0), -- 白天起始世界时刻（06:00），支持 ClockHM(时, 分) 公式写法
		DayEndClock = ClockHM(22, 45), -- 白天结束 / 入夜起始世界时刻（22:45），支持 ClockHM(时, 分) 公式写法
		NightEndClock = ClockHM(5, 45), -- 黑夜终点及黎明阻塞冻结时刻（05:45），支持 ClockHM(时, 分) 公式写法
		DisplayClockMode = "Segmented" :: "Segmented" | "Uniform", -- 模拟时钟流速映射模式："Segmented" 为白天/黑夜各自匀速（精准对齐起止点）；"Uniform" 为全天按总时长全局匀速
		DisplayClockStepMinutes = 5, -- HUD 模拟时钟跳字步长，分钟（正整数，按步长向下取整对齐格点；如 1=每分钟跳，5=每5分钟跳，15=每15分钟跳）
		DisplayClockUse12Hour = false, -- HUD 模拟时钟是否使用 12 小时制（false 为 24 小时制如 22:45；true 为 12 小时制如 10:45 PM）
		ClockSmoothSeconds = 1.0, -- 小幅跨度（如黎明阻塞解除后）世界时钟平滑过渡时长，秒
		LightingTransitionSeconds = 4.0, -- 昼夜天空与光照过渡时长，秒
	},
	Lighting = {
		-- Day 与 Keyframes 使用相同字段。ClockTime 是世界时刻（小时，0～24，不含 24）。
		-- Brightness 是全局光照亮度。Ambient 和 OutdoorAmbient 分别是遮蔽区域与室外的环境光颜色。
		-- AtmosphereDensity 是大气密度（0～1）。AtmosphereHaze 是大气雾霭强度，数值越大越朦胧。
		Day = { -- 关键帧列表为空时的回退光照，也用于销毁光照视图时恢复白天
			ClockTime = 15.0,
			Brightness = 2.0,
			Ambient = Color3.fromRGB(100, 105, 135),
			OutdoorAmbient = Color3.fromRGB(115, 120, 155),
			AtmosphereDensity = 0.072,
			AtmosphereHaze = 0.7,
		},
		-- 24 小时关键帧表（按 ClockTime 升序排列，跨零点自动闭环插值）
		Keyframes = {
			{
				ClockTime = 0.0,
				Brightness = 0.50,
				Ambient = Color3.fromRGB(30, 36, 56),
				OutdoorAmbient = Color3.fromRGB(22, 28, 46),
				AtmosphereDensity = 0.22,
				AtmosphereHaze = 1.6,
			},
			{
				ClockTime = 5.0,
				Brightness = 0.65,
				Ambient = Color3.fromRGB(45, 50, 74),
				OutdoorAmbient = Color3.fromRGB(40, 45, 70),
				AtmosphereDensity = 0.19,
				AtmosphereHaze = 1.4,
			},
			{
				ClockTime = 6.0,
				Brightness = 1.15,
				Ambient = Color3.fromRGB(92, 85, 108),
				OutdoorAmbient = Color3.fromRGB(108, 92, 114),
				AtmosphereDensity = 0.13,
				AtmosphereHaze = 1.05,
			},
			{
				ClockTime = 8.0,
				Brightness = 1.75,
				Ambient = Color3.fromRGB(98, 102, 130),
				OutdoorAmbient = Color3.fromRGB(112, 116, 150),
				AtmosphereDensity = 0.085,
				AtmosphereHaze = 0.80,
			},
			{
				ClockTime = 12.0,
				Brightness = 2.25,
				Ambient = Color3.fromRGB(108, 114, 144),
				OutdoorAmbient = Color3.fromRGB(124, 130, 165),
				AtmosphereDensity = 0.068,
				AtmosphereHaze = 0.62,
			},
			{
				ClockTime = 15.0,
				Brightness = 2.0,
				Ambient = Color3.fromRGB(100, 105, 135),
				OutdoorAmbient = Color3.fromRGB(115, 120, 155),
				AtmosphereDensity = 0.072,
				AtmosphereHaze = 0.7,
			},
			{
				ClockTime = 17.5,
				Brightness = 1.35,
				Ambient = Color3.fromRGB(106, 84, 104),
				OutdoorAmbient = Color3.fromRGB(126, 94, 108),
				AtmosphereDensity = 0.125,
				AtmosphereHaze = 1.0,
			},
			{
				ClockTime = 18.5,
				Brightness = 0.72,
				Ambient = Color3.fromRGB(48, 48, 72),
				OutdoorAmbient = Color3.fromRGB(42, 42, 68),
				AtmosphereDensity = 0.19,
				AtmosphereHaze = 1.4,
			},
			{
				ClockTime = 21.0,
				Brightness = 0.55,
				Ambient = Color3.fromRGB(32, 38, 58),
				OutdoorAmbient = Color3.fromRGB(24, 30, 48),
				AtmosphereDensity = 0.22,
				AtmosphereHaze = 1.6,
			},
		},
		OutdoorLights = {
			DuskOnStartClock = 17.0, -- 室外路灯/商铺灯黄昏开始渐亮时刻
			DuskOnEndClock = 18.5, -- 室外路灯/商铺灯完全点亮时刻
			DawnOffStartClock = 5.5, -- 室外路灯/商铺灯黎明开始渐灭时刻
			DawnOffEndClock = 6.75, -- 室外路灯/商铺灯完全熄灭时刻
			ContainerPaths = { -- 相对于 Workspace.NeonContractDistrict 的灯具容器路径，斜杠分隔子层级
				"StreetUpgrade",
				"UpperStreetCompletion",
				"StairEntranceHouse/EntryLamp",
				"deck",
			},
		},
	},
	Respawn = {
		DelaySeconds = 10, -- 黑夜被怪物击杀后的地下室复活等待时长，秒
		WipeBannerSeconds = 3.5, -- 全员同时死亡触发团灭后，彻底重开前的结算提示时长，秒
	},
	Spectator = {
		DeathHoldSeconds = 1.1, -- 死亡后定格原机位时长，秒（避免跟随倒地布娃娃晃动）
		TransitionSeconds = 0.45, -- 观战切镜与复活归位平滑运镜时长，秒
		CameraDistanceStuds = 12, -- 观战落点相对目标后方距离，studs
		CameraHeightStuds = 4.5, -- 观战落点相对目标上方高度，studs
		CameraClearanceStuds = 0.8, -- 观战射线避障退让间隙，studs
	},
	Schedule = {
		FirstCrisisNight = 1, -- 首次允许触发互斥危机（法阵/怪物蛋）的夜晚序号（从 1 起）
		MaxCrisesPerNight = 2, -- 单个黑夜最多触发互斥危机的次数上限
		StepInterval = 0.25, -- 夜间总控调度器推进步长，秒
		CheckInterval = 5.0, -- 夜间空闲时调度轮询间隔，秒
		InitialNightDelay = 60.0, -- 入夜后首次调度前的缓冲等待时长，秒
		CooldownAfterCrisis = 25.0, -- 上一危机彻底结束后，下次调度前的冷却时长，秒
		MinRemainingSecondsToTrigger = 15.0, -- 黑夜剩余时间低于该值时不再开启新任务，秒
		TriggerChancePerCheck = 0.35, -- 满足冷却与条件后每次轮询的触发概率，0～1
		WallRitualWeight = 50, -- 互斥抽取中墙壁召唤法阵的权重
		CorpseEggWeight = 50, -- 互斥抽取中尸体变异/怪物蛋的权重
	},
	FogHunt = {
		SampleInterval = 0.2, -- 玩家所在楼层与危险值采样周期，秒
		WarnSeconds = 20, -- 非安全区停留进入预警阶段的累计阈值，秒
		ApproachSeconds = 35, -- 怪物 A 开始向玩家方位接近的累计阈值，秒
		ChaseSeconds = 50, -- 怪物 A 锁定玩家展开追逐攻击的累计阈值，秒
		BasementResetSeconds = 10, -- 跨入一楼门内后清零个人危险所需的连续躲藏时长，单位为秒；门内、楼梯和地下室连续计时，出门中断
		VisionRange = 45, -- 怪物 A 前向视野锥探测距离，studs
		VisionHalfAngleDeg = 55, -- 怪物 A 前向视野半角（总视角 110°），度
		ProximityDetectRange = 8, -- 怪物 A 贴身 360° 感知距离，studs
		VisionDangerRateMultiplier = 2.5, -- 被视野锁定/追击时危险值累计倍率
		SearchDuration = 4.0, -- 脱离视线后搜寻最后目击点时长，秒
		EmptyFloorRetreatDelaySeconds = 2.0, -- 楼上（FirstFloor）连续无存活玩家达到该时长后，怪物 A 放弃搜寻并走回远离地下路口的撤退点，秒
		PatrolPauseMin = 1.5, -- 巡逻到点停顿张望最小时长，秒
		PatrolPauseMax = 2.5, -- 巡逻到点停顿张望最大时长，秒
		PatrolLookSweepDeg = 42, -- 巡逻停顿左右摆头扫描角度，度
		HitAggroDuration = 8.0, -- 受击反击锁定攻击者时长，秒
		EnrageHpRatio = 0.5, -- 怪物 A 触发半血狂暴的血量比例阈值
		EnrageChaseSpeedMultiplier = 1.22, -- 狂暴状态下追击移速倍率
		FirstFloorAtmosphereDensity = 0.68, -- 浓雾生效且本地玩家在一楼/楼梯时的 Atmosphere 密度
		FirstFloorAtmosphereHaze = 4.5, -- 浓雾生效且本地玩家在一楼/楼梯时的 Atmosphere Haze
		BasementAtmosphereDensity = 0.26, -- 浓雾生效但本地玩家完全进入地下室时的 Atmosphere 密度
		BasementAtmosphereHaze = 1.4, -- 浓雾生效但本地玩家完全进入地下室时的 Atmosphere Haze
		HeartbeatCurveExponent = 1.45, -- 危险进度映射心跳与红框强度的非线性曲线幂次（>1 前段温和、中后段压迫感更强）
		HeartbeatMinSpeed = 0.75, -- 危险进度刚大于 0 时的最低心跳播放倍速
		HeartbeatMaxSpeed = 1.75, -- 危险进度满 100%（追击阶段）时的最高心跳播放倍速
		HeartbeatMinVolume = 0.25, -- 危险进度刚大于 0 时的最低心跳音量倍率
		HeartbeatMaxVolume = 1.40, -- 危险进度满 100%（追击阶段）时的最高心跳音量倍率
		HeartbeatFadeInSeconds = 0.25, -- 心跳与红框强度上升时的平滑过渡时长，秒
		HeartbeatFadeOutSeconds = 0.65, -- 进入一楼门内安全区或浓雾解除时心跳声的平滑淡出时长，单位为秒
		RedVignetteMinColor = Color3.fromRGB(130, 18, 28), -- 低危险度时全屏红框的基础暗红色
		RedVignetteMaxColor = Color3.fromRGB(225, 16, 30), -- 满危险度（100%）时全屏红框的浓郁鲜红色
		RedVignetteMinTransparency = 0.90, -- 危险进度刚大于 0 时红框的最淡透明度（越大越淡，0～1）
		RedVignetteMaxTransparency = 0.18, -- 危险进度满 100% 时红框的基础最浓透明度（越小越红，0～1）
		RedVignettePulseMinAmplitude = 0.03, -- 低危险度时红框随心跳脉动的透明度振幅
		RedVignettePulseMaxAmplitude = 0.12, -- 满危险度时红框随心跳脉动的透明度振幅
		RedVignetteMinPulseHz = 0.85, -- 低危险度时红框脉动基础频率，Hz
		RedVignetteMaxPulseHz = 2.15, -- 满危险度时红框脉动最高频率，Hz
		MonsterAHeartbeatStartDistance = 60, -- 怪物 A 在非地下室区域触发心跳与红框的起始距离（超出该距离进度为 0%），studs
		MonsterAHeartbeatMaxDistance = 10, -- 怪物 A 心跳与红框达到 100% 满强度的贴近距离，studs
	},
	SummonFog = {
		MinRadius = 12, -- 召唤进度接近 0% 时的初始水平影响半径（下限），studs
		MaxRadius = 90, -- 召唤进度达 100% 时的最大水平影响半径（覆盖全地下室与楼梯口），studs
		RadiusCurveExponent = 0.80, -- 召唤进度映射水平影响半径的非线性曲线幂次（<1 时前段扩散更直观）
		DensityCurveExponent = 1.25, -- 召唤进度映射视野浓雾强度的指数拉爆曲线幂次（>1 时中后段快速压浓）
		GlobalBasementFloorStartProgress = 0.35, -- 召唤进度超过该阈值后开始抬升全地下室保底雾权重（0～1）
		GlobalBasementFloorMaxWeight = 0.62, -- 满进度时远离召唤点在地下室任意角落仍保持的保底浓雾权重（0～1）
		AtmosphereOuterFalloffRatio = 1.30, -- 距离感知外边界相对于当前雾半径的倍率（>=1，保证进出雾圈自然过渡）
		VerticalInfluenceTolerance = 20, -- 召唤雾感知的最大垂直高度差（适配全地下室层高与楼梯过渡），studs
		FadeInSeconds = 0.45, -- 召唤进度上升或怪物存活阶段雾效平滑增强的过渡时长，秒
		FadeOutSeconds = 1.6, -- 进度下降、法阵清除、尸蛋击破或怪物死亡后雾效平滑淡出的时长，秒
		ClearFogStart = 20, -- 低进度起步或淡出末端的起雾距离（确保与 Atmosphere 切换衔接无跳变），studs
		ClearFogEnd = 130, -- 低进度起步或淡出末端的能见度上限，studs
		FullFogStart = 2, -- 满进度或怪物存活时极限压迫起雾距离，studs
		FullFogEnd = 18, -- 满进度或怪物存活时极限压迫最大能见度，studs
		FogFloorIntensity = 0.20, -- 召唤刚开始即产生轻微可见纵深雾的基础起步强度（0～1）
		LockedEraseFogStartBonus = 8, -- 按 E 锁定俯拍擦除法阵时额外增加的起雾距离（保证法阵纹路清晰），studs
		LockedEraseFogEndBonus = 20, -- 按 E 锁定俯拍擦除法阵时额外拓宽的能见度距离，studs
		NightGogglesFogEndMultiplier = 1.65, -- 佩戴夜视镜（PERM-05）时对 FogEnd 的能见度拓宽倍率
		OriginLightYOffset = 2.6, -- 召唤点脉动点光源相对召唤点基准面的高度偏移，studs
		OriginLightMinBrightness = 0.55, -- 低进度召唤点脉动点光源基础亮度
		OriginLightMaxBrightness = 2.2, -- 满进度召唤点脉动点光源基础亮度
		OriginLightPulseAmplitude = 0.45, -- 召唤点点光源呼吸脉动亮度振幅（0～1）
		OriginLightPulseHz = 1.35, -- 召唤点点光源呼吸脉动频率，Hz
		OriginLightMinRange = 12, -- 低进度召唤点脉动点光源照明半径，studs
		OriginLightMaxRange = 24, -- 满进度召唤点脉动点光源照明半径，studs
		RitualTheme = {
			FogColor = Color3.fromRGB(56, 14, 18), -- 法阵召唤期间低饱和深暗血烟雾色（凸显亮纹与怪物轮廓）
			OriginLightColor = Color3.fromRGB(195, 32, 42), -- 法阵召唤点脉动暗红点光色
		},
		EggTheme = {
			FogColor = Color3.fromRGB(42, 16, 62), -- 尸蛋孵化期间低饱和深暗靛紫瘴雾色
			OriginLightColor = Color3.fromRGB(162, 64, 235), -- 尸蛋召唤点脉动暗紫点光色
		},
	},
	WallRitual = {
		InitialLitRatio = 0.30, -- 法阵生成时服务端初始点亮比例，0～1，按微格总数取整
		IntroVisualSeconds = 0.60, -- 客户端亮纹从裂隙向外展开并追上实际进度的时长，秒
		EraseGrowthPauseBelowRatio = 0.20, -- 有效擦除结算后剩余比例不高于此值（<=）时暂停自然增长并清零残留预算，0～1
		EraseGrowthPauseSeconds = 1.5, -- 有效擦除刷新整座法阵共用的增长暂停时间，秒，暂停期间不累积增长且触发时清零残留预算
		ClearToleranceRatio = 0.015, -- 剩余亮纹 <= 1.5% 且本帧玩家有效擦除时自动顺滑收尾触发 Cleared
		ResidueHintThreshold = 0.05, -- 剩余亮纹 <= 5% 时强化残留亮点闪烁引导，0～1
		FullGrowSeconds = 60, -- 无人干预时法阵从 0% 生长到 100% 的理论总时长，秒
		HighDangerThreshold = 0.80, -- 高危闪烁、粒子与震动表现阈值，0～1
		InteractRange = 18, -- 按 E 进入画符的交互距离（适配地面放大阵法与多人站位），studs
		BrushRadiusUV = 0.042, -- 笔刷在阵法 UV 空间的有效擦除半径
		EraseSpeedScale = 1.0, -- 接触亮纹抹除时的画笔速度上限缩放倍率（1.0 为复用白模画符默认上限）
		MaxPainters = 4, -- 同一法阵允许同时锁定画符的最大人数
		EraseBatchInterval = 0.08, -- 客户端批量上传擦除格子的间隔，秒
		BrushSyncInterval = 0.075, -- 客户端远端画笔位置广播节流间隔，秒
		MonsterDurationSeconds = 38, -- 达 100% 召唤的怪物 B 在地下室追杀持续时长，秒
		MonsterBEmergeStunSeconds = 1.9, -- 阵法 100% 后怪物 B 衔接战斗姿态的硬直时长，秒
		MonsterBSummon = {
			AnimationId = "rbxassetid://113538108459295", -- 怪物 B 从法阵现身时播放的召唤动画资产 URI
			ReferenceSealSpan = 17.5, -- 动画预览的方形阵面边长，studs
			ReferenceRigScale = 1.1522221565, -- 动画预览骨架在该阵面上的模型缩放
			CollapseSeconds = 0.25, -- 满进度瞬间阵法吸光坍缩时长，秒
			BurstSeconds = 0.45, -- 深渊裂隙撕裂爆裂与触须/锁链崩断时长，秒
			TailHoldSeconds = 0.20, -- 爆裂后保持剪辑尾帧凝实定格时长，秒
			BlendSeconds = 0.90, -- 从尾帧平滑过渡到战斗待机的时长，秒
			TotalVisualSeconds = 2.15, -- 客户端裂隙残骸与余雾收尾总时长，秒
			PreviewHandoffTimeoutSeconds = 0.85, -- 虚影等待实体就绪握手的最大兜底超时，秒
			Stage2Threshold = 0.45, -- 阶段二（裂隙扩张+触须探出）进度阈值
			Stage3Threshold = 0.80, -- 阶段三（高危抽搐+失真预兆）进度阈值
			ScreenVignetteDuration = 1.20, -- 破阵瞬间深渊暗角与轻微去饱和恢复时长，秒
			KickedPainterImpactMultiplier = 1.35, -- 被强制震退画符玩家的冲击反馈倍率
			RitualVocals = {
				Stage1IntervalMin = 7.0, -- 阶段一（0~45%）发声最小随机间隔，秒
				Stage1IntervalMax = 11.0, -- 阶段一（0~45%）发声最大随机间隔，秒
				Stage1Volume = 0.65, -- 阶段一闷吼基础音量倍率
				Stage2IntervalMin = 4.5, -- 阶段二（45~80%）发声最小随机间隔，秒
				Stage2IntervalMax = 7.5, -- 阶段二（45~80%）发声最大随机间隔，秒
				Stage2Volume = 0.85, -- 阶段二挣扎/低吼基础音量倍率
				Stage3IntervalMin = 2.2, -- 阶段三（80~100%）发声最小随机间隔，秒
				Stage3IntervalMax = 4.0, -- 阶段三（80~100%）发声最大随机间隔，秒
				Stage3Volume = 1.05, -- 阶段三焦躁嘶鸣基础音量倍率
				EraseRollbackThreshold = 0.08, -- 玩家连续擦回累计进度达到该值时触发受阻嘶声
				EraseResistCooldown = 5.0, -- 擦除反抗触发独立冷却，秒
				LockedVolumeMultiplier = 1.15, -- 锁定俯拍擦除时贴身压迫音量加成倍率
				PitchJitter = 0.07, -- 每次发声的 ±7% 音高随机微扰
				MutualExclusionSeconds = 1.8, -- 与入场/阶段跃迁及上次发声之间的最小互斥间隔，秒
				VisualPulseSeconds = 0.35, -- 发声同步驱动虚影描边瞬闪与触须抽搐的持续时长，秒
			},
		},
		GroundSize = Vector3.new(15.0, 15.0, 0.3), -- 地面阵法承载面默认尺寸（正方形贴合阵法边缘，若场景存在 GroundRitualTemplate 则以其 Size 为准），studs
		BaseSigilSpan = 7.5, -- 原墙面阵法正方形基准边长（用于按模板尺寸自动换算相机/画笔缩放），studs
		BaseCameraDistance = 8.0, -- 原墙面基准相机距离（用于按比例自动换算俯拍高度，25×25 地面模板下约 26.7 studs），studs
		GroundCameraFov = 66, -- 俯拍锁定镜头视野角（与 BaseCameraDistance 配合降低机位高度并保持舒适占屏），度
		GroundSurfaceOffset = 0.04, -- 地面阵法顶面高于地板的防闪烁偏移，studs
		MonsterPreviewExteriorTransparency = 0.45, -- 自由视角下阵法中央钻出怪物的半透明虚影透明度
		MonsterPreviewLockedStartTransparency = 0.80, -- 锁定绘画视角低进度时虚影透明度
		MonsterPreviewLockedPeakTransparency = 0.52, -- 锁定绘画视角高进度时虚影透明度
		MonsterPreviewBrushAvoidTransparency = 0.88, -- 画笔靠近阵法中心时自动局部淡化透明度，防挡笔
	},
	CorpseEgg = {
		EscapeDurationMin = 8, -- 变异尸体跑出笼外的期望最小时长，秒
		EscapeDurationMax = 12, -- 变异尸体出笼的兜底超时时长（超时直接到位产蛋），秒
		EscapeMoveSpeed = 9.5, -- 变异尸体出笼奔跑速度，studs/s
		HatchDuration = 52, -- 怪物蛋从产生到孵化完成的倒计时，秒
		HighDangerRemainingSeconds = 15, -- 孵化剩余时间低于该值时强化全员高危预警，秒
		EggBaseHp = 100, -- 怪物蛋基础耐久值（按真实武器伤害扣减）
		DebrisLifetimeSeconds = 2.5, -- 击破/孵化残骸留存时长，秒
		AwakenRiseSeconds = 0.8, -- 白尸苏醒抽搐起身时长，秒
		CocoonDurationSeconds = 1.8, -- 到位后菌丝结茧化卵过渡时长，秒
		PreHatchImminentSeconds = 3.0, -- 孵化最后 3 秒前兆蓄力窗口，秒
		MonsterCEmergeStunSeconds = 1.6, -- 怪物 C 破壳登场硬直/咆哮窗口，秒
		MonsterCEmergeChargeSeconds = 0.25, -- 怪物 C 壳内蓄力爆裂时长，秒
		MonsterCEmergeLeapSeconds = 0.80, -- 怪物 C 高抛越过壳沿扑落壳外时长，秒
		MonsterCEmergeLeapDistance = 7.5, -- 怪物 C 破壳壳外落点目标水平距离，studs
		MonsterCEmergeLeapPeakHeight = 6.8, -- 怪物 C 腾跃抛物线相对地面根高的额外顶升高度（越过 6.47 残壳），studs
		RepelPlayerRadius = 1.6, -- 玩家排开判定水平碰撞估算半径，studs
		RepelSafetyMargin = 1.2, -- 尸蛋外侧额外排开安全余量，studs
		SpawnPushbackSpeed = 16, -- 成蛋瞬间对滞留玩家的温和水平外推速度，studs/s
		ShellHatchStartTransparency = 0.05, -- 怪物蛋开始孵化时的蛋壳起始透明度（0=完全不透明，1=完全透明；默认 0.05，前期近实心遮挡壳内怪物）
		ShellHatchEndTransparency = 0.85, -- 怪物蛋临近破壳时的蛋壳目标透明度（0~1；默认 0.85，随孵化进度按 smoothstep 平滑过渡至此值以透出壳内怪物）
	},
	Monsters = {
		PlayerCountHpScale = 0.35, -- 房间每多 1 名玩家，怪物与蛋血量的额外倍率增量（0 表示固定血量）
		DayIndexHpScale = 0.10, -- 每递增 1 天，怪物与蛋血量的额外倍率增量（0 表示不随天数成长）
		StuckCheckSeconds = 1.2, -- 防卡死监测时间窗口，秒
		StuckMinDistance = 0.8, -- 监测窗口内最小有效位移阈值，studs
		PathRecomputeSeconds = 0.45, -- 同层 PathfindingService 路径重算周期，秒
		DirectChaseDistance = 14.0, -- 同层无遮挡直线直追的水平距离阈值，studs
		AttackWindupTurnRate = 4.5, -- 攻击前摇期允许的缓慢转向角速度，rad/s
		AttackWindupMoveFactor = 0.65, -- 攻击前摇期顺步前冲移速占追击移速的比例（0~1）
		TargetLeadPingScale = 0.5, -- 攻击触发与追击外推使用的网络延迟倍率（0.5 近似单程上行延迟）
		TargetLeadBaseSeconds = 0.06, -- 引擎物理复制基础滞后补偿时长，秒
		TargetLeadMinSeconds = 0.06, -- 外推提前量下限，秒
		TargetLeadMaxSeconds = 0.22, -- 外推提前量上限（防止高延迟尖峰导致过度外推），秒
		TargetLeadMaxSpeed = 50.0, -- 外推采信的玩家水平速度上限（过滤异常击退/抖动），studs/s
		ChaseLeadFactor = 0.65, -- 追击目标点相对攻击外推的轻度外推系数（0~1）
		AttackHitLeadScale = 1.0, -- 命中校验针对逃跑目标的延迟外推系数（防隔空受击）
		MonsterA = {
			BaseHp = 600, -- 怪物 A 基础生命值
			PatrolSpeed = 10.0, -- 一楼巡逻游荡移速，studs/s
			ChaseSpeed = 18.5, -- 追逐锁定玩家移速，studs/s
			AttackDamage = 45, -- 单次攻击伤害
			AttackWindupSeconds = 0.50, -- 攻击前摇时长，秒
			AttackActiveSeconds = 0.14, -- 挥击有效判定窗口时长，秒
			AttackRecoverySeconds = 0.58, -- 攻击后摇收招时长，秒
			AttackAnimSpeed = 1.0, -- 常态攻击动画播放倍速
			EnragedAttackSpeedMultiplier = 1.15, -- 狂暴状态下攻速与动画倍速倍率
			AttackWindupMoveFactor = 0.65, -- 攻击前摇期顺步前冲移速占追击移速的比例
			AttackCooldown = 1.4, -- 攻击间隔，秒
		},
		MonsterB = {
			BaseHp = 450, -- 怪物 B 基础生命值
			PatrolSpeed = 16.0, -- 地下室巡逻移速，studs/s
			ChaseSpeed = 26.5, -- 地下室/楼梯高速追杀移速，studs/s
			AttackDamage = 55, -- 单次攻击伤害
			AttackWindupSeconds = 0.36, -- 攻击前摇时长，秒
			AttackActiveSeconds = 0.12, -- 挥击有效判定窗口时长，秒
			AttackRecoverySeconds = 0.14, -- 攻击后摇收招时长，秒
			AttackAnimSpeed = 0.62, -- 常态攻击动画播放倍速
			EnragedAttackSpeedMultiplier = 1.0, -- 狂暴状态下攻速与动画倍速倍率
			AttackWindupMoveFactor = 0.65, -- 攻击前摇期顺步前冲移速占追击移速的比例
			AttackCooldown = 1.0, -- 攻击间隔，秒
		},
		MonsterC = {
			BaseHp = 1200, -- 怪物 C 基础生命值
			PatrolSpeed = 16.0, -- 跨层搜寻移速，studs/s
			ChaseSpeed = 23.0, -- 跨层追杀移速，studs/s
			Lethal = true, -- 命中是否直接致死
			AttackDamage = 999999, -- 致命伤害兜底值
			AttackWindupSeconds = 0.48, -- 攻击前摇时长，秒
			AttackActiveSeconds = 0.13, -- 挥击有效判定窗口时长，秒
			AttackRecoverySeconds = 0.22, -- 攻击后摇收招时长，秒
			AttackAnimSpeed = 1.0, -- 常态攻击动画播放倍速（对齐 0.83s 爬姿扑咬关键帧）
			EnragedAttackSpeedMultiplier = 1.0, -- 狂暴状态下攻速与动画倍速倍率
			AttackWindupMoveFactor = 0.65, -- 攻击前摇期顺步前冲移速占追击移速的比例
			AttackCooldown = 1.2, -- 攻击间隔，秒
		},
	},
	Sounds = {
		-- 专用事件音效缺失时使用下列 ReplicatedStorage.Sounds 模板名回退。
		NightStart = "AltarPlace", -- 入夜提示
		DayStart = "CoinReward", -- 黎明到来及浓雾解除提示
		WarnCue = "AltarLoop", -- 浓雾危险阶段变化及被怪物 A 发现时的预警
		RitualAppear = "UIOpen", -- 召唤法阵出现
		RitualRiftLoop = "RitualHum", -- 法阵裂隙持续期间的循环环境声
		RitualTentacleCreep = "RitualAppear", -- 法阵进度升入下一阶段时的裂隙与触须提示
		RitualCollapse = "RitualSummon", -- 法阵满进度时的坍缩
		RitualErase = "PaintStroke", -- 玩家有效擦除法阵亮纹
		RitualComplete = "PaintComplete", -- 玩家清除召唤法阵
		RitualSummon = "ExplosionSound", -- 怪物 B 召唤爆发
		EggMutate = "BodyPickup", -- 尸体开始变异及变异阶段提示
		EggSpawn = "AltarPlace", -- 变异完成并生成怪物蛋
		EggWarn = "AltarLoop", -- 怪物蛋进入高危阶段的预警
		EggHit = "HitImpact", -- 怪物蛋受击
		EggBreak = "BodyStun", -- 玩家打破怪物蛋
		EggHatch = "ExplosionSound", -- 怪物蛋孵化
	},
	Settlement = {
		VoteCountdownSeconds = 30, -- 多人局至少 1 人同意同队再次挑战后启动的自动倒计时时长，秒（超时后已同意者同队重开，未同意者返回大厅）
		ResetTimeoutSeconds = 12, -- 客户端进入重置锁定态后等待服务端新局就绪信号的最长兜底时长，秒（超时则提示重置失败并允许重试）
		WinSkullIcon = "rbxassetid://74497663048178", -- 通关胜利结算页顶部断角怒目冒气恶魔骷髅图标资源 ID（上传后回填 rbxassetid://）
		FailSkullIcon = "rbxassetid://136989248123003", -- 全员阵亡结算页顶部挑眉得意恶魔骷髅图标资源 ID（上传后回填 rbxassetid://）
	},
	SoulSearch = {
		BaseChance = 0.01, -- 进入第 7 天后，单具白膜完成祭坛转化/自动炼化时找到灵魂的基础概率（0~1）
		StepChance = 0.001, -- 每次转化未找到灵魂后累加的概率步长（手动祭坛与自动炼化台共享计数，0~1）
		MaxChance = 1.0, -- 祭坛寻找灵魂的单次判定概率上限（0~1）
	},
}

-- ============================================================================
-- 10. PlayerDamagePresentation（玩家受伤、低血量与死亡反馈）
-- ============================================================================
GameConfig.PlayerDamagePresentation = {
	LowHealthRatio = 0.50, -- 血量比例小于或等于此值时启用低血量反馈，0～1
	HitDedupeSec = 0.20, -- 同一玩家受击反馈的去重窗口，秒
	DeathDedupeSec = 0.60, -- 同一玩家死亡反馈的去重窗口，秒
	RemoteMaxDistance = 120, -- 相机播放其他玩家受伤或死亡音效与特效的距离上限，studs
	RedScreen = { -- 本地玩家屏幕红闪及低血量呼吸效果，透明度 0 为完全可见，1 为完全透明
		FlashInSec = 0.04, -- 红闪达到峰值所需时长，秒
		FadeOutSec = 0.60, -- 默认受击红闪淡出时长，秒
		PeakTransparency = 0.15, -- 默认红闪峰值透明度，0～1
		DeathIntensity = 1.0, -- 死亡红闪峰值强度，0～1，1 为完全可见
		DeathFadeOutSec = 0.80, -- 死亡红闪淡出时长，秒
		BreathingPeakTransparency = 0.40, -- 低血量呼吸红光最明显时的透明度，0～1
		BreathingBaseTransparency = 0.85, -- 低血量呼吸红光最弱时的透明度，0～1
		BreathingHalfCycleSec = 0.70, -- 呼吸红光从弱到强或从强到弱的单程时长，秒
		BreathingFadeOutSec = 0.50, -- 退出低血量状态时呼吸红光的淡出时长，秒
	},
	Highlight = { -- 角色受击时的高亮
		DurationSec = 0.45, -- 高亮保持时长，秒
		FillColor = Color3.fromRGB(255, 45, 45), -- 角色剪影填充色
		OutlineColor = Color3.fromRGB(255, 120, 120), -- 角色轮廓描边色
		FillTransparency = 0.65, -- 填充透明度，0～1
		OutlineTransparency = 0.10, -- 描边透明度，0～1
	},
	CameraShake = { -- 本地玩家镜头震动，位移与旋转振幅随时间衰减
		NormalDurationSec = 0.22, -- 普通受击震动时长，秒
		HeavyDurationSec = 0.30, -- 重度受击震动时长，秒
		DeathDurationSec = 0.40, -- 死亡震动时长，秒
		NormalTranslation = 0.28, -- 普通受击的初始位移振幅，studs
		HeavyTranslation = 0.42, -- 重度受击的初始位移振幅，studs
		DeathTranslation = 0.55, -- 死亡时的初始位移振幅，studs
		NormalRotationDeg = 1.1, -- 普通受击的初始旋转振幅，度
		HeavyRotationDeg = 1.6, -- 重度受击的初始旋转振幅，度
		DeathRotationDeg = 2.0, -- 死亡时的初始旋转振幅，度
		FrequencyHz = 22, -- 镜头震动基准频率，Hz
	},
	Vfx = { -- 受伤时抛散的方块特效
		PoolInitial = 4, -- 每档预先创建的特效实例数
		PoolMax = 12, -- 每档特效池实例数上限，应不小于 PoolInitial
		Stage1Count = 8, -- 普通受击每次抛散的方块数
		Stage1Duration = 0.38, -- 普通受击特效的持续时长，秒
		Stage2Count = 16, -- 低血量受击每次抛散的方块数
		Stage2Duration = 0.48, -- 低血量受击特效的持续时长，秒
		Stage3Count = 28, -- 死亡时抛散的方块数
		Stage3Duration = 0.60, -- 死亡特效的持续时长，秒
	},
	Sounds = { -- ReplicatedStorage.Sounds 下的玩家反馈音效模板
		Hurt = "PlayerHurt", -- 受击音效
		Death = "PlayerDeath", -- 死亡音效
	},
}

-- ============================================================================
-- 11. PlayerHealthBar（玩家头顶血条与扣血拖尾）
-- ============================================================================
GameConfig.PlayerHealthBar = {
	HighRatio = 2 / 3, -- 血量比例大于此值时使用高血量贴图，0～1
	MediumRatio = 1 / 3, -- 血量比例大于此值且不超过 HighRatio 时使用中血量贴图，0～1
	BarImageHigh = "rbxassetid://126599533484751", -- 高血量填充贴图资产 URI
	BarImageMedium = "rbxassetid://111213450281834", -- 中血量填充贴图资产 URI
	BarImageLow = "rbxassetid://117124846227158", -- 低血量填充贴图资产 URI
	BarInnerWidth = 157, -- 满血填充和扣血拖尾的最大宽度，像素
	FullHideDelaySec = 2.0, -- 受伤后恢复满血时，血条继续显示的时长，秒
	MaxDistance = 100, -- 相机可见头顶血条的最远距离，studs
	RootOffsetY = 3.2, -- 血条在角色根部件上缘之上的世界 Y 轴偏移，studs
	FillLerpSpeed = 18, -- 当前血条宽度追随实际血量的指数插值速率，s⁻¹
	TrailHoldSec = 0.28, -- 扣血后拖尾开始收缩前的停留时长，秒
	TrailLerpSpeed = 6.5, -- 拖尾宽度收缩至当前血条的指数插值速率，s⁻¹
	LowPulseHz = 5.0, -- 血量大于 0 且不超过 MediumRatio 时血条变色的频率，Hz
	LowPulseTint = Color3.fromRGB(255, 160, 160), -- 低血量脉冲最强时的血条染色，与白色往复插值
}

-- ============================================================================
-- 12. LobbyTeam & MatchStart（大厅匹配组队入场与游戏等待开局）
-- ============================================================================
-- 场景类型枚举（用于共享入口区分大厅场景与游戏场景）
GameConfig.SceneType = {
	Unknown = 0, -- 未知场景（未匹配到已配置的大厅或游戏 PlaceId）
	Lobby = 1, -- 大厅等待与组队匹配场景
	Game = 2, -- 局内加工与恐怖昼夜主玩法场景
}

-- 场景类型值类型定义
export type SceneType = number

-- 根据当前 PlaceId 解析所属场景类型（支持可选 placeId 参数以便离线测试注入）
function GameConfig.GetCurrentSceneType(placeId: number?): SceneType
	local currentPlaceId: unknown = if placeId ~= nil then placeId else game.PlaceId
	if type(currentPlaceId) ~= "number" or currentPlaceId <= 0 then
		return GameConfig.SceneType.Unknown
	end
	if GameConfig.LobbyPlaceId > 0 and currentPlaceId == GameConfig.LobbyPlaceId then
		return GameConfig.SceneType.Lobby
	end
	if GameConfig.GamePlaceId > 0 and currentPlaceId == GameConfig.GamePlaceId then
		return GameConfig.SceneType.Game
	end
	return GameConfig.SceneType.Unknown
end

-- 窗口标识表（由 UIManager 注册与打开）
GameConfig.WindowId = {
	CreateTeam = "CreateTeam", -- 大厅建队参数配置弹窗标识
	PermanentShop = "PermanentShop", -- 跨场景永久道具商城与装备库弹窗标识
	PermanentUpgrade = "PermanentUpgrade", -- 大厅钻石永久升级弹窗标识
	Settlement = "Settlement", -- 局内胜利与失败团队结算弹窗标识
	Reconnect = "Reconnect", -- 大厅断线重连提示弹窗标识
}

-- 大厅组队区域状态枚举（通过 TeamArea Model 的 State 属性同步给客户端）
GameConfig.LobbyTeamAreaState = {
	WaitingToCreateTeam = 0, -- 空闲等待建队状态（绿灯）
	CreatingTeam = 1, -- 某位玩家正在弹窗配置队伍中（红灯）
	WaitingToStart = 2, -- 队伍已建立，等待队员加入及发车倒计时（未满黄灯，满员红灯）
}

-- 大厅组队区域 Model 挂载的 Attribute 键名常量
GameConfig.LobbyTeamAreaAttribute = {
	State = "State", -- 当前区域状态值，对应 LobbyTeamAreaState
	PlayerCount = "PlayerCount", -- 当前队伍内已加入玩家数量，整数
	PlayerCountLimit = "PlayerCountLimit", -- 当前队伍允许人数上限，1～4 人
	Countdown = "Countdown", -- 当前阶段剩余倒计时，秒
	IsFriendsOnly = "IsFriendsOnly", -- 是否仅允许队长好友加入，布尔值
}

-- 客户端尝试加入队伍失败的原因枚举
GameConfig.TeamJoinFailedReason = {
	TeamFull = 1, -- 目标队伍人数已达上限
	NotFriend = 2, -- 目标队伍开启仅好友加入且当前玩家与队长非好友
}

-- 大厅组队规则与计时配置
GameConfig.LobbyTeam = {
	AreaCount = 4, -- 大厅中放置的组队区域数量（TeamArea1 ~ TeamArea4），个
	PlayerCountMin = 1, -- 创建队伍时允许设置的最小人数上限，人
	PlayerCountLimit = 4, -- 创建队伍时允许设置的最大人数上限，人
	CreateTeamTimeMax = 20, -- 玩家打开建队弹窗后的配置操作限时，秒（超时自动取消并进入冷却）
	CreateTeamCooldown = 2, -- 主动取消或超时取消建队后，该玩家再次触发建队的冷却时长，秒
	TeleportWaitTime = 20, -- 队伍创建成功后等待其他玩家加入并传送发车的总倒计时，秒
	FullCountdownTime = 5, -- 队伍人数达到上限后自动缩短至的发车倒计时，秒
	JoinFailNotifyInterval = 0.5, -- 同一玩家重复触碰不可入队伍时的失败提示最小节流间隔，秒
}

-- 游戏场景全局对局状态枚举（通过 workspace 的 GamePlayState 属性同步给客户端）
GameConfig.GamePlayState = {
	WaitingForPlayers = 0, -- 游戏服开局前等待组队玩家到齐与加载完成的冻结状态
	Playing = 1, -- 对局已正式开启，昼夜时钟与玩法系统正常运行
}

-- 游戏场景 workspace 全局属性键名常量
GameConfig.GameAttribute = {
	GamePlayState = "GamePlayState", -- 当前游戏服对局状态，对应 GamePlayState
}

-- 游戏服开局等待与到齐判定配置
GameConfig.MatchStart = {
	WaitTimeout = 20, -- 等待组队玩家全部就绪的最长超时时间，秒（超时后自动解锁开局，防止个别玩家掉线卡死全队）
	StudioDefaultPlayerCount = 1, -- Studio 单独 Play 启动游戏场景时默认预期人数，人
}

-- 从大厅传送进私有游戏服时携带的 TeleportData 类型契约
export type GameTeleportData = {
	startPlayerCount: number, -- 本次发车队伍预期进入游戏服的玩家总人数，人
	teamLeaderUserId: number?, -- 队长 UserId（仅用于追踪与扩展）
	teamMemberUserIds: { number }?, -- 队员 UserId 列表（仅用于追踪与扩展）
	matchId: string?, -- 本局断线重连唯一对局 ID（由大厅生成，游戏服与公共表共用）
	roundId: string?, -- 本局结算幂等 ID（由大厅统一生成，与 settledRoundIds 对齐）
	accessCode: string?, -- 本局私服 ReservedServerAccessCode（供游戏服玩家离场时写入个人 reconnectData）
	isReconnect: boolean?, -- 是否为断线重连传送（true 时游戏服跳过等待门禁与开场演出并恢复快照）
}

-- ============================================================================
-- 13. PermanentItems（场外永久型道具配置、同服赠礼商品映射与数值调优）
-- ============================================================================
-- 永久道具基础定义类型
export type PermanentItemConfig = {
	id: number, -- 配表正整数主键（1..N，全端及存档唯一标识）
	productId: number, -- 关联的 DeveloperProduct ID（自购专用）
	giftProductId: number, -- 独立赠礼 DeveloperProduct ID（0 表示暂未开放赠礼，严禁与 productId 复用）
	showInShop: boolean, -- 是否在商城、大厅展台与装备库展示上架（false 表示下架，拦截新购与赠礼但保留已拥有兼容）
	priority: string, -- 优先级分组（"P0" / "P1" / "P2"）
	sortOrder: number, -- 商城列表显示排序序号，升序
	name_t: string, -- 道具标题源文案（配表驱动，供自动本地化）
	slot_t: string, -- 槽位与形态源文案（配表驱动，供自动本地化）
	desc_t: string, -- 效果说明源文案（配表驱动）
	standSubtitle_t: string, -- 展台 3D 信息卡副标题源文案（配表驱动，供自动本地化）
	standSubtitleLines_t: { string }, -- 展台与画笔商店副标题要点列表源文案（配表支持单字符串或 JSON 数组，供逐条本地化）
	standBullets_t: { string }, -- 展台 3D 信息卡要点列表源文案（配表驱动，支持任意条数，供自动本地化）
	priceRobux: number, -- 当前售卖 Robux 价格
	originalPriceRobux: number?, -- 划线原价（可选，用于限时折扣展示）
	equipMode: string, -- 道具穿戴触发形态（"Bundle" | "Accessory" | "AutoBrush"）
	previewModel: string, -- 商城 3D ViewportFrame 与展台使用的 Models.Previews 模型名
	cosmeticModels: { string }, -- 角色身上挂载的 Models.Previews 模型名列表
	toggleSettingKey: string?, -- 装备库显隐开关在 PermanentLoadoutSettings 中的字段名
	unlockBrushSkinId: string?, -- 拥有该道具时同步解锁的符文刷皮肤 ID
	startBonusCoins: number, -- 每局开局及重开时发放的启动金币，DC
	grantTalismanCount: number, -- 首次获得该道具时入库的替身护符枚数
	attributeName: string, -- 同步到 Player Instance Attribute 的布尔键名
	accentColor: Color3, -- UI 卡片与展台主题强调色
}

-- 符文刷外观皮肤定义类型
export type PermanentBrushSkinConfig = {
	id: string, -- 皮肤唯一编码（"Default" | "BloodMoon" | "MasterAbyss"）
	effectModelName: string, -- ReplicatedStorage.Models.Effects 下的 3D 悬浮画笔模板名
	accentColor: Color3, -- 装备库卡片高亮颜色
	paintRadiusScale: number, -- 白膜画符笔迹半径倍率（乘以 Paint.Brush.Radius，仅影响判定半径与范围光圈，不缩放 3D 笔刷模型，默认 1.0）
	paintSpeedScale: number, -- 白膜画符落笔最大移动速度倍率（乘以 Paint.Brush.DrawMaxSpeedPixels，默认 1.0）
	ritualRadiusScale: number, -- 夜间法阵擦除判定半径倍率（乘以 Horror.WallRitual.BrushRadiusUV，仅影响判定半径与范围光圈，不缩放 3D 笔刷模型，默认 1.0）
	ritualSpeedScale: number, -- 夜间法阵擦除最大移动速度倍率（乘以 Horror.WallRitual.EraseSpeedScale，默认 1.0）
	batchBonus: number, -- 手动画符台额外并发连画白膜槽位加成（整数，单位：具，受 MasterBrushMaxSlots 上限约束，默认 0）
}

-- 永久道具整型主键语义常量（与《永久道具表.xlsx》id 列一一对应）
GameConfig.PermanentItemId = table.freeze({
	StarterGearBox = 1, -- 新手启程装备箱
	GoldenGreedPouch = 2, -- 聚宝黄金钱袋
	MasterRuneBrush = 3, -- 大师级深渊符文刷
	HyperMagnetBelt = 4, -- 超导磁吸腰带与涡轮靴
	DemonNightGoggles = 5, -- 恶魔夜视护目镜
}) :: { [string]: number }

local rawPermanentItems = require(script.PermanentItemData) :: { { [string]: unknown } }

local function ParsePermanentHexColor(rawHex: unknown): Color3
	if typeof(rawHex) ~= "string" then
		return Color3.new(1, 1, 1)
	end
	local clean = string.gsub(rawHex, "^#", "")
	if #clean ~= 6 then
		return Color3.new(1, 1, 1)
	end
	local r = tonumber(string.sub(clean, 1, 2), 16)
	local g = tonumber(string.sub(clean, 3, 4), 16)
	local b = tonumber(string.sub(clean, 5, 6), 16)
	if not r or not g or not b then
		return Color3.new(1, 1, 1)
	end
	return Color3.fromRGB(r, g, b)
end

local function ParsePermanentStringList(rawValue: unknown): { string }
	local out: { string } = {}
	if typeof(rawValue) == "table" then
		for _, entry in rawValue :: { unknown } do
			if typeof(entry) == "string" and entry ~= "" then
				table.insert(out, entry)
			end
		end
	elseif typeof(rawValue) == "string" and rawValue ~= "" then
		local trimmed = rawValue
		if string.sub(trimmed, 1, 1) == "[" then
			for quoted in string.gmatch(trimmed, '"([^"]+)"') do
				if quoted ~= "" then
					table.insert(out, quoted)
				end
			end
		else
			for token in string.gmatch(trimmed, "[^,]+") do
				local item = string.match(token, "^%s*(.-)%s*$")
				if item and item ~= "" then
					table.insert(out, item)
				end
			end
		end
	end
	return table.freeze(out) :: { string }
end

local function ParsePermanentSubtitleLines(rawValue: unknown): { string }
	local out: { string } = {}
	if typeof(rawValue) == "table" then
		for _, entry in rawValue :: { unknown } do
			if typeof(entry) == "string" then
				local trimmed = string.match(entry, "^%s*(.-)%s*$")
				if trimmed and trimmed ~= "" then
					table.insert(out, trimmed)
				end
			end
		end
	elseif typeof(rawValue) == "string" then
		local trimmed = string.match(rawValue, "^%s*(.-)%s*$")
		if trimmed and trimmed ~= "" then
			if string.sub(trimmed, 1, 1) == "[" then
				for quoted in string.gmatch(trimmed, '"([^"]+)"') do
					local item = string.match(quoted, "^%s*(.-)%s*$")
					if item and item ~= "" then
						table.insert(out, item)
					end
				end
			else
				table.insert(out, trimmed)
			end
		end
	end
	return table.freeze(out) :: { string }
end

local permanentItemsMap: { [number]: PermanentItemConfig } = {}
local permanentItemOrderList: { number } = {}
local parsedPermanentRows: { PermanentItemConfig } = {}

for index, row in rawPermanentItems do
	local id = row.id
	assert(typeof(id) == "number" and id >= 1 and id % 1 == 0, "PermanentItemData[" .. tostring(index) .. "].id must be positive int")
	local productId = row.productId
	assert(typeof(productId) == "number" and productId >= 0, "PermanentItemData[" .. tostring(index) .. "].productId must be number")
	local giftProductRaw = row.giftProductId
	local giftProductId = if typeof(giftProductRaw) == "number" and giftProductRaw >= 0 then giftProductRaw else 0
	assert(
		giftProductId == 0 or giftProductId ~= productId,
		"PermanentItemData[" .. tostring(index) .. "].giftProductId must differ from productId"
	)
	local sortOrder = if typeof(row.sortOrder) == "number" then row.sortOrder else id
	local showInShop = if typeof(row.showInShop) == "boolean" then row.showInShop else true
	local origPriceRaw = row.originalPriceRobux
	local originalPrice: number? = if typeof(origPriceRaw) == "number" and origPriceRaw > 0 then origPriceRaw else nil
	local toggleRaw = row.toggleSettingKey
	local toggleKey: string? = if typeof(toggleRaw) == "string" and toggleRaw ~= "" then toggleRaw else nil
	local skinRaw = row.unlockBrushSkinId
	local unlockSkinId: string? = if typeof(skinRaw) == "string" and skinRaw ~= "" then skinRaw else nil

	local subtitleLines = ParsePermanentSubtitleLines(row.standSubtitle_t)

	local entry: PermanentItemConfig = table.freeze({
		id = id,
		productId = productId,
		giftProductId = giftProductId,
		showInShop = showInShop,
		priority = if typeof(row.priority) == "string" then row.priority else "P0",
		sortOrder = sortOrder,
		name_t = if typeof(row.name_t) == "string" then row.name_t else tostring(id),
		slot_t = if typeof(row.slot_t) == "string" then row.slot_t else "",
		desc_t = if typeof(row.desc_t) == "string" then row.desc_t else "",
		standSubtitle_t = if #subtitleLines > 0 then table.concat(subtitleLines, "\n") else "",
		standSubtitleLines_t = subtitleLines,
		standBullets_t = ParsePermanentStringList(row.standBullets_t),
		priceRobux = if typeof(row.priceRobux) == "number" then row.priceRobux else 0,
		originalPriceRobux = originalPrice,
		equipMode = if typeof(row.equipMode) == "string" then row.equipMode else "Accessory",
		previewModel = if typeof(row.previewModel) == "string" then row.previewModel else "",
		cosmeticModels = ParsePermanentStringList(row.cosmeticModels),
		toggleSettingKey = toggleKey,
		unlockBrushSkinId = unlockSkinId,
		startBonusCoins = if typeof(row.startBonusCoins) == "number" then row.startBonusCoins else 0,
		grantTalismanCount = if typeof(row.grantTalismanCount) == "number" then row.grantTalismanCount else 0,
		attributeName = if typeof(row.attributeName) == "string" then row.attributeName else "",
		accentColor = ParsePermanentHexColor(row.accentColorHex),
	})
	assert(permanentItemsMap[id] == nil, "Duplicate permanent item id: " .. tostring(id))
	permanentItemsMap[id] = entry
	table.insert(parsedPermanentRows, entry)
end

table.sort(parsedPermanentRows, function(a: PermanentItemConfig, b: PermanentItemConfig): boolean
	if a.sortOrder ~= b.sortOrder then
		return a.sortOrder < b.sortOrder
	end
	return a.id < b.id
end)
for _, entry in parsedPermanentRows do
	table.insert(permanentItemOrderList, entry.id)
end

-- 永久道具显示顺序（同时用于服务端枚举与客户端商城列表排序，源自 PermanentItemData 配表）
GameConfig.PermanentItemOrder = table.freeze(permanentItemOrderList) :: { number }

-- 永久道具配置主表（统一按正整数 id 索引，源自 PermanentItemData 配表）
GameConfig.PermanentItems = table.freeze(permanentItemsMap) :: { [number]: PermanentItemConfig }

-- 符文刷外观皮肤顺序与配置（P0 含 Default + BloodMoon + MasterAbyss，预留 P2 扩展）
GameConfig.PermanentBrushSkinOrder = {
	"Default",
	"BloodMoon",
	"MasterAbyss",
} :: { string }

GameConfig.PermanentBrushSkins = {
	Default = {
		id = "Default", -- 基础默认符文刷
		effectModelName = "PaintBrush", -- 对应 ReplicatedStorage.Models.Effects.PaintBrush
		accentColor = Color3.fromRGB(165, 130, 235),
		paintRadiusScale = 1.0, -- 默认笔刷白膜画符半径倍率（1.0 = 0.16 studs）
		paintSpeedScale = 1.0, -- 默认笔刷白膜画符速度倍率（1.0 = 550 px/s）
		ritualRadiusScale = 1.0, -- 默认笔刷夜间法阵擦除半径倍率（1.0 = 0.042 UV）
		ritualSpeedScale = 1.0, -- 默认笔刷夜间法阵擦除速度倍率（1.0）
		batchBonus = 0, -- 默认笔刷无额外画符槽位加成
	},
	BloodMoon = {
		id = "BloodMoon", -- 血月猩红符文刷（StarterGearBox id=1 解锁）
		effectModelName = "PaintBrush_BloodMoon", -- 对应 ReplicatedStorage.Models.Effects.PaintBrush_BloodMoon
		accentColor = Color3.fromRGB(255, 72, 92),
		paintRadiusScale = 1.5, -- 血月笔刷白膜画符半径倍率（1.0 = 0.16 studs）
		paintSpeedScale = 1.0, -- 血月笔刷白膜画符速度倍率（1.0 = 550 px/s）
		ritualRadiusScale = 1.0, -- 血月笔刷夜间法阵擦除半径倍率（1.0 = 0.042 UV）
		ritualSpeedScale = 1.0, -- 血月笔刷夜间法阵擦除速度倍率（1.0）
		batchBonus = 0, -- 血月笔刷无额外画符槽位加成
	},
	MasterAbyss = {
		id = "MasterAbyss", -- 大师级深渊符文刷（MasterRuneBrush id=3 解锁）
		effectModelName = "PaintBrush_MasterAbyss", -- 对应 ReplicatedStorage.Models.Effects.PaintBrush_MasterAbyss
		accentColor = Color3.fromRGB(255, 185, 65),
		paintRadiusScale = 2.0, -- 深渊笔刷白膜画符半径倍率（1.0 = 0.16 studs）
		paintSpeedScale = 1.0, -- 深渊笔刷白膜画符速度倍率（1.0 = 550 px/s）
		ritualRadiusScale = 1.35, -- 深渊笔刷夜间法阵擦除半径倍率（+35%）
		ritualSpeedScale = 1.30, -- 深渊笔刷夜间法阵擦除速度倍率（+30%）
		batchBonus = 1, -- 深渊笔刷手动画符台额外并发连画白膜槽位加成（+1 具）
	},
} :: { [string]: PermanentBrushSkinConfig }

-- 永久道具系统全局数值与安全调优参数
GameConfig.PermanentTuning = {
	MaxProcessedReceipts = 64, -- 账号存档保留的最近订单幂等号上限，防止存档体积无限膨胀
	LoadoutUpdateInterval = 0.12, -- 客户端修改显隐/皮肤的最小请求间隔，秒
	GiftSessionExpireSeconds = 180, -- 服务端待赠礼挂单的兼容内存缓存有效期，秒
	GiftPendingStoreName = "PermanentGiftPending_v1", -- 跨服赠礼挂单 MemoryStore SortedMap 名称
	GiftPendingTtlSeconds = 86400, -- 跨服赠礼挂单 TTL（秒，覆盖跨服重放窗口）
	GiftInboxDataStoreName = "PermanentGiftInbox_v1", -- 受赠方离线收件箱 DataStore 名称
	GiftInboxMaxEntries = 32, -- 单玩家离线赠礼收件箱上限
	TalismanConfirmSeconds = 6.0, -- 死亡后弹出替身护符复活确认窗并暂缓团灭的限时，秒
	TalismanInvulnSeconds = 5.0, -- 替身护符原地复活后的无敌时长，秒
	GoldPouchSaleMultiplier = 2.0, -- PERM-02 聚宝黄金钱袋出售金币独立乘区倍率
	MasterBrushBatchBonus = 1, -- 兼容保留字段（三把笔刷的独立槽位加成已收归 PermanentBrushSkins.batchBonus）
	MasterBrushMaxSlots = 6, -- 手动画符台支持的最大并发白膜槽位数，具
	MasterBrushRitualRadiusScale = 1.35, -- 兼容保留字段（三把笔刷的独立法阵半径倍率已收归 PermanentBrushSkins.ritualRadiusScale）
	MasterBrushRitualSpeedScale = 1.30, -- 兼容保留字段（三把笔刷的独立法阵速度倍率已收归 PermanentBrushSkins.ritualSpeedScale）
	MasterBrushRitualMaxDotsPerPacket = 32, -- 持有加速类笔刷时单次擦除包基础允许上报的最大采样点数
	MagnetExtraRadiusStuds = 8, -- PERM-04 磁吸拾取在基础 Range 上额外增加的半径，studs（总 16）
	MagnetScanInterval = 0.15, -- 服务端自动范围磁吸扫描周期，秒
	MagnetMaxPullPerTick = 2, -- 单个玩家单次扫描最多同时吸入的白膜数，防单帧波动
	MagnetDepositIntervalScale = 0.5, -- PERM-04 倒入牢笼/快速通道间隔倍率（耗时减半）
	MagnetThrowIgnoreSeconds = 4.0, -- 手动扔出白膜落地后屏蔽全员自动磁吸的保护时长，秒
	NightGogglesAtmosphereDensity = 0.45, -- PERM-05 夜间一楼浓雾目标密度（原 0.68，等效提升约 40% 可视距离）
	NightGogglesAtmosphereHaze = 2.7, -- PERM-05 夜间一楼浓雾目标 Haze（原 4.5）
	NightGogglesFogParticleAlphaOffset = 0.25, -- PERM-05 夜间减弱一楼雾粒子遮挡的不透明度增量
}

-- 地下室召唤阵客人轮换与交易演出配置
GameConfig.Customer = {
	TemplateNames = {
		"Customer_01", -- 客人模板 1（assetId: 13642239001）
		"Customer_02", -- 客人模板 2（assetId: 6211841600）
		"Customer_03", -- 客人模板 3（assetId: 14478219044）
		"Customer_04", -- 客人模板 4（assetId: 16528705435）
		"Customer_05", -- 客人模板 5（assetId: 1011341742）
		"Customer_06", -- 客人模板 6（assetId: 3448980062）
		"Customer_07", -- 客人模板 7（assetId: 518653498）
		"Customer_08", -- 客人模板 8（assetId: 157599653）
	}, -- 客人模型模板名称列表（位于 ReplicatedStorage.Models.Characters）
	InitialReady = true, -- 开局后首位客人是否立即处于待命可提交状态
	WaitMinSeconds = 10.0, -- 客人离开黑雾后等待下一位客人出场的最小间隔，秒
	WaitMaxSeconds = 30.0, -- 客人离开黑雾后等待下一位客人出场的最大间隔，秒
	WalkSpeed = 7.5, -- 客人进出黑雾的行走移动速度，studs/秒
	WalkDistance = 12.0, -- 客人进出黑雾往返的单程位移距离，studs
	StandOffset = Vector3.new(0, 0, 0), -- 相对 SummoningCircle 基准站位的三维微调偏移，studs
	CrystalFlySeconds = 0.52, -- 提交晶石（药水）飞向客人胸口的单枚飞行时长，秒
	CrystalStaggerSeconds = 0.06, -- 多枚晶石依次起飞的错峰间隔，秒
	CrystalVisualMax = 6, -- 单次提交最多同时飞出的晶石视觉数量，枚
	CoinTossDelaySeconds = 0.45, -- 客人收下晶石后开始抛出金币的延迟时长，秒
	CoinFlySeconds = 0.65, -- 单枚金币飞向目标玩家的飞行时长，秒
	CoinStaggerSeconds = 0.05, -- 多枚金币依次抛出的错峰间隔，秒
	CoinVisualMin = 3, -- 单次交易最少抛出的金币视觉数量，枚
	CoinVisualMax = 8, -- 单次交易最多抛出的金币视觉数量，枚
	PayoutDelaySeconds = 1.05, -- 服务端从交易发起到金币抵达玩家并入账的延迟时长，秒
	LeaveDelaySeconds = 1.05, -- 客人等待接收晶石并抛出金币后再转身离场的停留时长，秒
	VoiceDelaySeconds = 0.45, -- 晶石到手/抛钞票瞬间触发语音与气泡的延迟时长，秒
	VoiceLeavePadSeconds = 0.20, -- 语音播完后客人在原地额外停留再转身离场的缓冲时长，秒
	BubbleTemplateName = "CustomerSpeechBubble", -- 客人头顶暗色气泡模板名（位于 ReplicatedStorage.UI）
	BubbleFadeInSeconds = 0.14, -- 气泡弹出缩放与淡入时长，秒
	BubbleFadeOutSeconds = 0.35, -- 语音播完后气泡淡出时长，秒
	BubbleHeadClearance = 1.6, -- 气泡锚点相对客人模型包围盒顶部的额外抬高偏移，studs
	VoiceGroupByTemplate = {
		Customer_01 = "Witch", -- 黑袍木偶头 → 女巫声线
		Customer_02 = "ImpAcolyte", -- 红皮红角 → 小恶魔信徒声线
		Customer_03 = "GluttonyDuke", -- 粗壮红皮 → 深渊暴食公爵声线
		Customer_04 = "HellMerchant", -- 灰白金肩章 → 地狱大魔商声线
		Customer_05 = "Slime", -- 纯白眼罩蝴蝶结 → 史莱姆声线
		Customer_06 = "ImpAcolyte", -- 顽皮角尾巴披风 → 小恶魔信徒声线（共用）
		Customer_07 = "AbyssalBeast", -- 纯黑将军南瓜肩饰 → 深渊怪物声线
		Customer_08 = "SkeletonTrader", -- 兜帽角冠圆眼镜 → 骷髅商人声线
	} :: { [string]: string }, -- 客人模型模板到成交语音声线组的映射表
	VoiceLines = {
		ImpAcolyte = {
			{ soundName = "CustomerVoice_ImpAcolyte_01", text = "Zikki-zak, zibará!", duration = 2.88 }, -- 小恶魔信徒第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_ImpAcolyte_02", text = "Tikki, tikki… zava!", duration = 2.56 }, -- 小恶魔信徒第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_ImpAcolyte_03", text = "Kipi na… zikkira?", duration = 2.16 }, -- 小恶魔信徒第 3 句（新增原声，秒）
			{ soundName = "CustomerVoice_ImpAcolyte_04", text = "Rakka tiki, véy!", duration = 2.48 }, -- 小恶魔信徒第 4 句（新增原声，秒）
			{ soundName = "CustomerVoice_ImpAcolyte_05", text = "Pika zu, makiri!", duration = 2.88 }, -- 小恶魔信徒第 5 句（新增原声，秒）
		}, -- 小恶魔信徒声线组
		HellMerchant = {
			{ soundName = "CustomerVoice_HellMerchant_01", text = "Vel korum, varesh.", duration = 2.24 }, -- 地狱大魔商第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_HellMerchant_02", text = "Tor velan, kor varesh.", duration = 2.64 }, -- 地狱大魔商第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_HellMerchant_03", text = "Dren varo, kel?", duration = 2.00 }, -- 地狱大魔商第 3 句（新增原声，秒）
			{ soundName = "CustomerVoice_HellMerchant_04", text = "Ah, zel korvain.", duration = 2.32 }, -- 地狱大魔商第 4 句（新增原声，秒）
			{ soundName = "CustomerVoice_HellMerchant_05", text = "Mor vek, talorin.", duration = 2.16 }, -- 地狱大魔商第 5 句（新增原声，秒）
		}, -- 地狱大魔商声线组
		GluttonyDuke = {
			{ soundName = "CustomerVoice_GluttonyDuke_01", text = "Mmm… Gromba nolúk!", duration = 3.84 }, -- 深渊暴食公爵第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_GluttonyDuke_02", text = "Mmm… grumba, makka rum!", duration = 4.64 }, -- 深渊暴食公爵第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_GluttonyDuke_03", text = "Brakka… nommu?", duration = 2.00 }, -- 深渊暴食公爵第 3 句（新增原声，秒）
			{ soundName = "CustomerVoice_GluttonyDuke_04", text = "Gorram, balúka!", duration = 2.32 }, -- 深渊暴食公爵第 4 句（新增原声，秒）
			{ soundName = "CustomerVoice_GluttonyDuke_05", text = "Dumma rok, grann!", duration = 1.84 }, -- 深渊暴食公爵第 5 句（新增原声，秒）
		}, -- 深渊暴食公爵声线组
		SkeletonTrader = {
			{ soundName = "CustomerVoice_SkeletonTrader_01", text = "Krekka tekka, morr!", duration = 3.20 }, -- 骷髅商人第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_SkeletonTrader_02", text = "Tik tak, kreshka tal!", duration = 2.56 }, -- 骷髅商人第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_SkeletonTrader_03", text = "Klek, klek… varka?", duration = 2.88 }, -- 骷髅商人第 3 句（新增原声，秒）
			{ soundName = "CustomerVoice_SkeletonTrader_04", text = "Rikka tok, zerr!", duration = 2.80 }, -- 骷髅商人第 4 句（新增原声，秒）
			{ soundName = "CustomerVoice_SkeletonTrader_05", text = "Skratta, vek tor.", duration = 2.56 }, -- 骷髅商人第 5 句（新增原声，秒）
		}, -- 骷髅商人声线组
		AbyssalBeast = {
			{ soundName = "CustomerVoice_AbyssalBeast_01", text = "Vohra… neth'ul.", duration = 2.88 }, -- 深渊怪物第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_AbyssalBeast_02", text = "Neth vala… zoruun.", duration = 2.80 }, -- 深渊怪物第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_AbyssalBeast_03", text = "Kharum… veshal.", duration = 2.40 }, -- 深渊怪物第 3 句（新增原声，秒）
			{ soundName = "CustomerVoice_AbyssalBeast_04", text = "Vohra… veshal.", duration = 2.33 }, -- 深渊怪物第 4 句（同角色剪辑，秒）
			{ soundName = "CustomerVoice_AbyssalBeast_05", text = "Zoruun… Kharum.", duration = 2.44 }, -- 深渊怪物第 5 句（同角色剪辑，秒）
		}, -- 深渊怪物声线组
		Witch = {
			{ soundName = "CustomerVoice_Witch_01", text = "Sssilava, kesh mirri.", duration = 3.60 }, -- 女巫第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_Witch_02", text = "Sira vela, shaa mirri.", duration = 2.72 }, -- 女巫第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_Witch_03", text = "Sira vela… kesh mirri.", duration = 2.48 }, -- 女巫第 3 句（同角色剪辑，秒）
			{ soundName = "CustomerVoice_Witch_04", text = "Sssilava… shaa mirri.", duration = 2.39 }, -- 女巫第 4 句（同角色剪辑，秒）
			{ soundName = "CustomerVoice_Witch_05", text = "Kesh mirri… Sssilava.", duration = 3.17 }, -- 女巫第 5 句（同角色剪辑，秒）
		}, -- 女巫声线组
		Slime = {
			{ soundName = "CustomerVoice_Slime_01", text = "Bulu-bulu… plípa!", duration = 2.16 }, -- 史莱姆第 1 句（前版原声，秒）
			{ soundName = "CustomerVoice_Slime_02", text = "Blumi bluma, plip plop!", duration = 2.24 }, -- 史莱姆第 2 句（前版原声，秒）
			{ soundName = "CustomerVoice_Slime_03", text = "Bulu-bulu, plip plop!", duration = 2.13 }, -- 史莱姆第 3 句（同角色剪辑，秒）
			{ soundName = "CustomerVoice_Slime_04", text = "Plípa! Blumi bluma!", duration = 2.01 }, -- 史莱姆第 4 句（同角色剪辑，秒）
			{ soundName = "CustomerVoice_Slime_05", text = "Plip, plip, plípa!", duration = 1.64 }, -- 史莱姆第 5 句（同角色剪辑，秒）
		}, -- 史莱姆声线组
	} :: { [string]: { { soundName: string, text: string, duration: number } } }, -- 7 类客人成交虚构语台词与时长清单
}

-- ============================================================================
-- 14. Diamonds & PermanentUpgrades（钻石货币、结算按夜奖励与局外永久升级配置）
-- ============================================================================
-- 局外永久升级单级配表条目类型
export type PermanentUpgradeTierConfig = {
	id: number, -- 配表正整数主键
	upgradeKey: PermanentUpgradeKey, -- 升级项内部英文标识
	sortOrder: number, -- 商店卡片排序序号，升序
	level: number, -- 当前对应等级（1～5）
	costDiamonds: number, -- 升至本级需消耗的钻石数量，钻
	effectValue: number, -- 本级生效累计总加成（FlatCoins 为 DC，Percent 为小数倍率）
	valueMode: string, -- 数值模式（"FlatCoins" | "Percent"）
	accentColor: Color3, -- 卡片主题强调色
}

-- 局外永久升级按项目聚合定义类型
export type PermanentUpgradeConfig = {
	key: PermanentUpgradeKey, -- 升级项内部英文标识
	sortOrder: number, -- 卡片从左到右排列序号
	valueMode: string, -- 数值模式（"FlatCoins" | "Percent"）
	accentColor: Color3, -- 卡片主题强调色
	maxLevel: number, -- 最大可升级等级（由配表动态推导，当前为 5）
	tiers: { [number]: PermanentUpgradeTierConfig }, -- 等级 1..maxLevel 到单级配置的映射
}

-- 结算按夜数发放钻石单档配表条目类型
export type SettlementDiamondTierConfig = {
	id: number, -- 配表正整数主键
	survivedNights: number, -- 完整度过的夜数（0～7）
	isVictory: boolean, -- 是否对应通关档位
	normalDiamonds: number, -- 常规结算奖励钻石，钻
	firstSettlementFloor: number, -- 首次结算保底钻石下限，钻
}

-- 恐怖事件按天配置单行条目类型（源自 HorrorDayData 配表）
export type HorrorDayConfig = {
	id: number, -- 配表正整数主键
	dayIndex: number, -- 天数序号（正整数，从 1 起）
	eggHatchSeconds: number, -- 怪物蛋成蛋后的孵化倒计时，秒（必须 > 0）
	eggHighDangerSeconds: number, -- 怪物蛋孵化高危预警剩余阈值，秒（>= 0）
	eggBaseHp: number, -- 怪物蛋基础耐久生命值（正整数）
	ritualFormSeconds: number, -- 法阵无人擦除时从出现到满阵出怪的实际秒数，秒（必须 > 0）
	ritualInitialLitRatio: number, -- 法阵生成时初始点亮比例（0 <= x < 1）
	monsterBDurationSeconds: number, -- 满阵召唤的怪物 B 在地下室追杀持续时长，秒（必须 > 0）
	maxCrisesPerNight: number, -- 单个黑夜最多触发互斥危机的次数上限（非负整数）
	initialNightDelay: number, -- 入夜后首次调度前的缓冲等待时长，秒（>= 0）
	cooldownAfterCrisis: number, -- 上一危机彻底结束后下次调度前的冷却时长，秒（>= 0）
	triggerChancePerCheck: number, -- 满足冷却与条件后每次轮询的触发概率（0 <= x <= 1）
	wallRitualWeight: number, -- 互斥抽取中召唤法阵的权重（非负整数）
	corpseEggWeight: number, -- 互斥抽取中尸体变异/怪物蛋的权重（非负整数）
	fogWarnSeconds: number, -- 浓雾非安全区停留进入预警阶段的累计阈值，秒（>= 0）
	fogApproachSeconds: number, -- 怪物 A 开始向玩家方位接近的累计阈值，秒（>= fogWarnSeconds）
	fogChaseSeconds: number, -- 怪物 A 锁定玩家展开追逐攻击的累计阈值，秒（>= fogApproachSeconds）
	hpDayMultiplier: number, -- 当天怪物与蛋的血量天数倍率（必须 > 0）
}

-- 升级项目合法键名常量表
GameConfig.PermanentUpgradeKey = table.freeze({
	StartingCoins = "startingCoins", -- 初始资金（每局开局与重开额外发放 DC）
	BrushSpeed = "brushSpeed", -- 笔刷速度（同步加快白膜画符与墙壁召唤法阵擦除速度）
	BonusDamage = "bonusDamage", -- 额外攻击伤害（放大玩家自身近战与枪械直接伤害）
})

local rawUpgradeRows = require(script.PermanentUpgradeData) :: { { [string]: unknown } }
local upgradeGroups: { [string]: PermanentUpgradeConfig } = {}
local upgradeOrderTmp: { PermanentUpgradeConfig } = {}

for index, row in rawUpgradeRows do
	local id = row.id
	assert(typeof(id) == "number" and id >= 1 and id % 1 == 0, "PermanentUpgradeData[" .. tostring(index) .. "].id must be positive int")
	local key = row.upgradeKey
	assert(
		key == "startingCoins" or key == "brushSpeed" or key == "bonusDamage",
		"PermanentUpgradeData[" .. tostring(index) .. "].upgradeKey invalid"
	)
	local typedKey = key :: PermanentUpgradeKey
	local level = row.level
	assert(typeof(level) == "number" and level >= 1 and level % 1 == 0, "PermanentUpgradeData[" .. tostring(index) .. "].level invalid")
	local costDiamonds = row.costDiamonds
	assert(typeof(costDiamonds) == "number" and costDiamonds >= 0 and costDiamonds % 1 == 0, "PermanentUpgradeData.costDiamonds invalid")
	local effectValue = row.effectValue
	assert(typeof(effectValue) == "number" and effectValue >= 0, "PermanentUpgradeData.effectValue invalid")
	local sortOrder = if typeof(row.sortOrder) == "number" then row.sortOrder else 1
	local valueMode = if typeof(row.valueMode) == "string" then row.valueMode else "FlatCoins"
	local accentColor = ParsePermanentHexColor(row.accentColorHex)

	local tier: PermanentUpgradeTierConfig = table.freeze({
		id = id,
		upgradeKey = typedKey,
		sortOrder = sortOrder,
		level = level,
		costDiamonds = costDiamonds,
		effectValue = effectValue,
		valueMode = valueMode,
		accentColor = accentColor,
	}) :: PermanentUpgradeTierConfig

	local group: PermanentUpgradeConfig? = upgradeGroups[typedKey]
	if not group then
		local newGroup: PermanentUpgradeConfig = {
			key = typedKey,
			sortOrder = sortOrder,
			valueMode = valueMode,
			accentColor = accentColor,
			maxLevel = 0,
			tiers = {} :: { [number]: PermanentUpgradeTierConfig },
		}
		group = newGroup
		upgradeGroups[typedKey] = newGroup
		table.insert(upgradeOrderTmp, newGroup)
	end
	local targetGroup = group :: PermanentUpgradeConfig
	assert(targetGroup.tiers[level] == nil, "Duplicate upgrade level for " .. typedKey .. " lv=" .. tostring(level))
	targetGroup.tiers[level] = tier
	if level > targetGroup.maxLevel then
		targetGroup.maxLevel = level
	end
end

table.sort(upgradeOrderTmp, function(a: PermanentUpgradeConfig, b: PermanentUpgradeConfig): boolean
	if a.sortOrder ~= b.sortOrder then
		return a.sortOrder < b.sortOrder
	end
	return a.key < b.key
end)

local permanentUpgradeOrderList: { PermanentUpgradeKey } = {}
for _, group in upgradeOrderTmp do
	table.freeze(group.tiers)
	table.freeze(group)
	table.insert(permanentUpgradeOrderList, group.key)
end

-- 局外永久升级卡片显示顺序（源自 PermanentUpgradeData 配表）
GameConfig.PermanentUpgradeOrder = table.freeze(permanentUpgradeOrderList) :: { PermanentUpgradeKey }

-- 局外永久升级配置主表（按 upgradeKey 索引，源自 PermanentUpgradeData 配表）
GameConfig.PermanentUpgrades = table.freeze(upgradeGroups) :: { [string]: PermanentUpgradeConfig }

local rawSettlementDiamondRows = require(script.SettlementDiamondData) :: { { [string]: unknown } }
local settlementDiamondMap: { [number]: SettlementDiamondTierConfig } = {}
local maxSettlementNights = 0

for index, row in rawSettlementDiamondRows do
	local id = row.id
	assert(typeof(id) == "number" and id >= 1 and id % 1 == 0, "SettlementDiamondData[" .. tostring(index) .. "].id must be positive int")
	local nights = row.survivedNights
	assert(typeof(nights) == "number" and nights >= 0 and nights % 1 == 0, "SettlementDiamondData.survivedNights invalid")
	local isVictory = row.isVictory == true
	local normalDiamonds = row.normalDiamonds
	assert(typeof(normalDiamonds) == "number" and normalDiamonds >= 0 and normalDiamonds % 1 == 0, "SettlementDiamondData.normalDiamonds invalid")
	local firstFloor = row.firstSettlementFloor
	assert(typeof(firstFloor) == "number" and firstFloor >= 0 and firstFloor % 1 == 0, "SettlementDiamondData.firstSettlementFloor invalid")
	assert(settlementDiamondMap[nights] == nil, "Duplicate survivedNights in SettlementDiamondData: " .. tostring(nights))
	settlementDiamondMap[nights] = table.freeze({
		id = id,
		survivedNights = nights,
		isVictory = isVictory,
		normalDiamonds = normalDiamonds,
		firstSettlementFloor = firstFloor,
	})
	if nights > maxSettlementNights then
		maxSettlementNights = nights
	end
end

-- 结算按完整夜数发放钻石档位表（索引为 0..MaxSettlementNights，源自 SettlementDiamondData 配表）
GameConfig.SettlementDiamondRewards = table.freeze(settlementDiamondMap) :: { [number]: SettlementDiamondTierConfig }

-- 钻石货币与局外升级工程防重/同步阈值配置
GameConfig.DiamondTuning = {
	MaxDiamonds = 1000000000, -- 账号钻石余额安全上限，防止异常溢出
	MaxSettledRoundIds = 32, -- 账号存档保留的最近已结算对局 ID 上限（定长滚动队列）
	MaxProcessedUpgradeRequestIds = 32, -- 账号存档保留的最近已处理购买请求 ID 上限（防连点与重试重复扣款）
	MaxPendingRewards = 16, -- 跨服写库失败时允许暂存的待补发奖励记录上限
	MaxSettlementNights = maxSettlementNights, -- 配表支持的最大完整夜数查表上限（默认 7 夜）
	SettlementSyncTimeoutSeconds = 8.0, -- 局内结算等待钻石存档确认的超时时间，秒（超时允许手动重试）
	AutoOpenAttributeName = "LobbyAutoOpenPermanentUpgrade", -- 服务端通过 TeleportData 解析后同步给大厅客户端的自动弹窗属性名
	TeleportAutoOpenKey = "openPermanentUpgradeIfEligible", -- 游戏服返回大厅时写入 TeleportData 的自动弹窗请求键名
}

local rawHorrorDayRows = require(script.HorrorDayData) :: { { [string]: unknown } }
local horrorDayMap: { [number]: HorrorDayConfig } = {}
local maxHorrorDayIndex = 0

local function AssertFiniteNumber(value: unknown, label: string): number
	assert(typeof(value) == "number" and value == value and math.abs(value) ~= math.huge, label .. " must be finite number")
	return value
end

for index, row in rawHorrorDayRows do
	local prefix = "HorrorDayData[" .. tostring(index) .. "]."
	local id = AssertFiniteNumber(row.id, prefix .. "id")
	assert(id >= 1 and id % 1 == 0, prefix .. "id must be positive int")
	local dayIndex = AssertFiniteNumber(row.dayIndex, prefix .. "dayIndex")
	assert(dayIndex >= 1 and dayIndex % 1 == 0, prefix .. "dayIndex must be positive int")
	assert(horrorDayMap[dayIndex] == nil, "Duplicate dayIndex in HorrorDayData: " .. tostring(dayIndex))

	local eggHatchSeconds = AssertFiniteNumber(row.eggHatchSeconds, prefix .. "eggHatchSeconds")
	assert(eggHatchSeconds > 0, prefix .. "eggHatchSeconds must be > 0")
	local eggHighDangerSeconds = AssertFiniteNumber(row.eggHighDangerSeconds, prefix .. "eggHighDangerSeconds")
	assert(eggHighDangerSeconds >= 0, prefix .. "eggHighDangerSeconds must be >= 0")
	local eggBaseHp = AssertFiniteNumber(row.eggBaseHp, prefix .. "eggBaseHp")
	assert(eggBaseHp >= 1 and eggBaseHp % 1 == 0, prefix .. "eggBaseHp must be positive int")

	local ritualFormSeconds = AssertFiniteNumber(row.ritualFormSeconds, prefix .. "ritualFormSeconds")
	assert(ritualFormSeconds > 0, prefix .. "ritualFormSeconds must be > 0")
	local ritualInitialLitRatio = AssertFiniteNumber(row.ritualInitialLitRatio, prefix .. "ritualInitialLitRatio")
	assert(ritualInitialLitRatio >= 0 and ritualInitialLitRatio < 1, prefix .. "ritualInitialLitRatio must be in [0, 1)")
	local monsterBDurationSeconds = AssertFiniteNumber(row.monsterBDurationSeconds, prefix .. "monsterBDurationSeconds")
	assert(monsterBDurationSeconds > 0, prefix .. "monsterBDurationSeconds must be > 0")

	local maxCrisesPerNight = AssertFiniteNumber(row.maxCrisesPerNight, prefix .. "maxCrisesPerNight")
	assert(maxCrisesPerNight >= 0 and maxCrisesPerNight % 1 == 0, prefix .. "maxCrisesPerNight must be non-negative int")
	local initialNightDelay = AssertFiniteNumber(row.initialNightDelay, prefix .. "initialNightDelay")
	assert(initialNightDelay >= 0, prefix .. "initialNightDelay must be >= 0")
	local cooldownAfterCrisis = AssertFiniteNumber(row.cooldownAfterCrisis, prefix .. "cooldownAfterCrisis")
	assert(cooldownAfterCrisis >= 0, prefix .. "cooldownAfterCrisis must be >= 0")
	local triggerChancePerCheck = AssertFiniteNumber(row.triggerChancePerCheck, prefix .. "triggerChancePerCheck")
	assert(triggerChancePerCheck >= 0 and triggerChancePerCheck <= 1, prefix .. "triggerChancePerCheck must be in [0, 1]")
	local wallRitualWeight = AssertFiniteNumber(row.wallRitualWeight, prefix .. "wallRitualWeight")
	assert(wallRitualWeight >= 0 and wallRitualWeight % 1 == 0, prefix .. "wallRitualWeight must be non-negative int")
	local corpseEggWeight = AssertFiniteNumber(row.corpseEggWeight, prefix .. "corpseEggWeight")
	assert(corpseEggWeight >= 0 and corpseEggWeight % 1 == 0, prefix .. "corpseEggWeight must be non-negative int")

	local fogWarnSeconds = AssertFiniteNumber(row.fogWarnSeconds, prefix .. "fogWarnSeconds")
	assert(fogWarnSeconds >= 0, prefix .. "fogWarnSeconds must be >= 0")
	local fogApproachSeconds = AssertFiniteNumber(row.fogApproachSeconds, prefix .. "fogApproachSeconds")
	assert(fogApproachSeconds >= fogWarnSeconds, prefix .. "fogApproachSeconds must be >= fogWarnSeconds")
	local fogChaseSeconds = AssertFiniteNumber(row.fogChaseSeconds, prefix .. "fogChaseSeconds")
	assert(fogChaseSeconds >= fogApproachSeconds, prefix .. "fogChaseSeconds must be >= fogApproachSeconds")
	local hpDayMultiplier = AssertFiniteNumber(row.hpDayMultiplier, prefix .. "hpDayMultiplier")
	assert(hpDayMultiplier > 0, prefix .. "hpDayMultiplier must be > 0")

	horrorDayMap[dayIndex] = table.freeze({
		id = id,
		dayIndex = dayIndex,
		eggHatchSeconds = eggHatchSeconds,
		eggHighDangerSeconds = eggHighDangerSeconds,
		eggBaseHp = eggBaseHp,
		ritualFormSeconds = ritualFormSeconds,
		ritualInitialLitRatio = ritualInitialLitRatio,
		monsterBDurationSeconds = monsterBDurationSeconds,
		maxCrisesPerNight = maxCrisesPerNight,
		initialNightDelay = initialNightDelay,
		cooldownAfterCrisis = cooldownAfterCrisis,
		triggerChancePerCheck = triggerChancePerCheck,
		wallRitualWeight = wallRitualWeight,
		corpseEggWeight = corpseEggWeight,
		fogWarnSeconds = fogWarnSeconds,
		fogApproachSeconds = fogApproachSeconds,
		fogChaseSeconds = fogChaseSeconds,
		hpDayMultiplier = hpDayMultiplier,
	})
	if dayIndex > maxHorrorDayIndex then
		maxHorrorDayIndex = dayIndex
	end
end

-- 恐怖事件按天配置主表（按 dayIndex 索引，源自 HorrorDayData 配表；缺表或超界时经 HorrorRules.ResolveHorrorDayConfig 兜底）
GameConfig.HorrorDayData = table.freeze(horrorDayMap) :: { [number]: HorrorDayConfig }

-- 恐怖天数表已配置的最大天数序号（超出该天数时运行时沿用最后一天配置）
GameConfig.MaxHorrorDayIndex = maxHorrorDayIndex

-- 埋点 StoreUI 事件使用的商城页面编号枚举（与 BI 埋点表保持一致）
GameConfig.StorePageId = {
	Diamond = 3, -- 钻石页（预留，当前版本未开放独立页面）
	StarterPack = 5, -- 新手礼包页（预留，当前版本未开放独立页面）
	PermanentShop = 6, -- 跨场景永久道具商城页（PermanentShopWindow）
	PersonalShop = 7, -- 局内个人升级商店页（PersonalShop）
	BruteShop = 8, -- 局内打手升级商店页（BruteShop）
	PermanentUpgrade = 9, -- 大厅局外永久升级页（PermanentUpgradeWindow）
}

-- 校验埋点上报的商城页面编号是否属于已登记的合法枚举整数
function GameConfig.IsValidStorePageId(pageId: unknown): boolean
	if type(pageId) ~= "number" or pageId ~= pageId or pageId % 1 ~= 0 then
		return false
	end
	for _, validId in GameConfig.StorePageId do
		if pageId == validId then
			return true
		end
	end
	return false
end

-- 断线重连系统全局配置（纯 DataStore 双表 + 复用原始 ReservedServerAccessCode）
GameConfig.Reconnect = {
	StoreName = "MatchReconnectStore", -- 独立房间公共表 DataStore 名称
	PersonalWindowSeconds = 300, -- 玩家个人断线重连有效窗口时长，秒（5 分钟）
	ActiveRoomTtlSeconds = 3600, -- 对局进行中公共表记录逻辑保底有效时长，秒（1 小时，防长局误过期）
	ClosingRoomTtlSeconds = 300, -- 关服 BindToClose 落盘时收紧的公共表有效时长，秒（5 分钟）
	MinWriteIntervalSeconds = 6, -- 同一 matchId 写入 MatchReconnectStore 的最小节流间隔，秒
	DawnBlockedRebuildBufferSeconds = 20, -- 关服处于 DawnBlocked 阶段时重建回退至黑夜末尾的缓冲时长，秒
	QualityBucketCount = 3, -- 紧凑品质计数数组固定长度（1=普通、2=金色、3=钻石）
	MaxQualityCount = 10000, -- 单个品质计数允许的最大合法上限（防异常脏数据）
	MaxIdLength = 64, -- matchId / roundId 字符串最大长度（字符）
	MaxAccessCodeLength = 512, -- ReservedServerAccessCode 字符串最大长度（字符）
	MaxLevelEntries = 32, -- 个人升级等级表允许的最大条目数
	MaxLevelValue = 100, -- 单项个人升级等级允许的最大合法值
	SessionBusyRetryDelays = table.freeze({ 1.0, 1.5, 2.0, 2.5 }), -- 存档租约 sessionBusy 退避重试等待间隔序列，秒
	StudioMockEnabled = false, -- Studio 本地离线调试开关（开启后大厅可模拟触发 ReconnectWindow 弹窗）
	PendingCheckAttributeName = "PendingReconnectCheck", -- 大厅同步查表期间挂载到 Player 的锁态属性名
}

return GameConfig
