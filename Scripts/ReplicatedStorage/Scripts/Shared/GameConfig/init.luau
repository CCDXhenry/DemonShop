-- 游戏基础配置：保留参考框架结构，末尾扩展恶魔商店参数
--!strict
local GameConfig = {}

local replicatedStorage: ReplicatedStorage = game:GetService("ReplicatedStorage")
local core = replicatedStorage:WaitForChild("Core")
local coreScripts = core:WaitForChild("Scripts")
local coreSharedScripts = coreScripts:WaitForChild("Shared")
local DateTimeExtension = require(coreSharedScripts:FindFirstChild("DateTimeExtension"))

--游戏版本
GameConfig.GameVersion = "1.0.0" -- 当前版本字符串，用于记录玩家首次进入的版本及统计构建版本
--本次AB测试版本
GameConfig.ABTestVersion = "1.0.0" -- 可获取玩家级 A/B 配置的最低首次进入版本，较早版本使用全局配置
--玩家存档数据版本
GameConfig.PlayerSaveInfoDataVersion = 0 -- 首次上线，沿用基础框架初始版本，不启用历史迁移
--正式版游戏id
GameConfig.GameId = 0000 -- 正式 Roblox 体验的 Universe ID，0 为未配置占位
if game.GameId == GameConfig.GameId then
	--游戏场景
	GameConfig.GamePlaceId = 0 -- 正式启动场景的 Place ID，0 为未配置占位
	--清除玩家数据场景
	GameConfig.ClearDataStorePlaceId = 0 -- 清档传送目标的 Place ID，0 时不发起清档传送
else
	--游戏场景
	GameConfig.GamePlaceId = 110812537538556 -- 非正式环境使用的启动场景 Place ID
	--清除玩家数据场景
	GameConfig.ClearDataStorePlaceId = 0 -- 清档传送目标的 Place ID，0 时不发起清档传送
end

--通行证id
GameConfig.GamePassId = {} :: { [string]: number } -- 通行证内部名称到 Roblox 通行证 ID 的映射，空表表示当前无通行证

--通行证价格
GameConfig.GamePassPrice = {} :: { [number]: number } -- 通行证 ID 到购买统计使用的价格映射，单位 Robux，空表表示未配置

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

--默认玩家存档
function GameConfig.CreateDefaultPlayerSaveInfo(now: number?): PlayerSaveInfo -- now 可传 Unix 时间戳（秒），省略时取服务器当前时间
	local timestamp = math.floor(now or os.time())
	local nowDate: DateTimeExtension.DateTimeTable = DateTimeExtension.GetDate(DateTime.fromUnixTimestamp(timestamp))
	return {
		dataVersion = GameConfig.PlayerSaveInfoDataVersion, -- 新存档使用的结构版本号
		coins = 0, -- 新玩家初始金币，非负整数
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
	}
end

--客户端自己的玩家信息
export type ClientLocalPlayerSaveInfo = {
	coins: number, -- 本地金币展示扩展
	--设置信息
	settingInfo: SettingInfo,
	--已拥有的通行证列表
	ownedGamePassList: { number },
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

GameConfig.AnalyticsFlushInterval = 8 -- 自定义统计批量发送及失败重试间隔，秒
GameConfig.FoundationShutdownSeconds = 25 -- 基础存档和统计共用的关服预算，秒

-- 本项目扩展参数：保持基础定义及类型顺序，业务参数在此追加。
GameConfig.RemoteConfigEnabled = false -- 默认不调用 ConfigService
GameConfig.DefaultPlayerConfig = {} :: PlayerConfigInfo -- 未启用或获取配置失败时使用
GameConfig.SettingRequestInterval = 0.12 -- 每玩家设置/资料请求最小间隔，秒
GameConfig.BGMTemplate = "BGM" -- 启用背景音乐，读取 Sounds 中的模板
GameConfig.GameAnalyticsEnabled = false -- 独立 GA 开关；需服务端配置本项目密钥
GameConfig.AnalyticsEnabled = false -- 外部统计默认关闭，需本项目有效配置
GameConfig.AnalyticsEndpoint = "" -- 未配置不发送 HTTP 请求
GameConfig.AnalyticsProjectId = "" -- 外部统计项目标识，不使用旧项目值
GameConfig.MaximumBodies = 60 -- 同服身体总量保护，避免反复丢弃后无限堆积
GameConfig.StreetPopulation = 18 -- 街道闲逛或晕倒的目标总数，具
GameConfig.SpawnInterval = 2 -- 捕获后补充间隔，秒
GameConfig.WeaponSourceAsset = 47433 -- 历史经典剑参考资产 ID，当前无运行时引用
GameConfig.WeaponSlashAnimation = "rbxassetid://18297503195" -- 武器 Tool 未挂 Slash 时的回退挥击，自动化店员共用
GameConfig.WeaponSlashSound = "rbxassetid://12222216" -- 武器 Tool 未挂 SlashSound 时的回退挥击音效
GameConfig.WeaponAnimationFade = 0.05 -- 挥击动画播放与停止时的淡入淡出时长，秒
GameConfig.BodyCarryAnimation = "rbxassetid://89598260606497" -- 玩家与 R15 打手左手徒手扛人动画资产
GameConfig.ClerkCarryAnimation = "rbxassetid://99312106507906" -- 自动店员搬运药水动画资产
GameConfig.CarryAnimationFade = 0.15 -- 拾取肩扛动作淡入淡出时间，秒
GameConfig.AttackRange = 7 -- 旧近战命中距离，studs，当前无运行时引用
GameConfig.AttackServerRange = 14 -- 旧近战服务端校验距离上限，studs，当前无运行时引用
GameConfig.AttackServerRangeBuffer = 12 -- 近战服务端在武器射程外附加的距离缓冲，studs
GameConfig.AttackMaxTargets = 32 -- 单次近战可上报的目标数上限
GameConfig.DebugAttackLog = false -- 攻击链路双端诊断 print 开关，排查完毕后可设为 false
GameConfig.AttackCooldown = 0.6 -- 旧近战攻击回退冷却时长，秒，当前无运行时引用
GameConfig.AttackCooldownTolerance = 0.06 -- 近战服务端冷却宽限，秒
GameConfig.AttackWindup = 0.16 -- 近战从挥击到校验命中的前摇时长，秒
GameConfig.AttackComboSeconds = 1.4 -- 旧近战连续挥击锁定同一目标的窗口时长，秒，当前无运行时引用
GameConfig.NpcStrollSpeed = 4.5 -- 街道白膜平时闲逛的移动速度，studs/s
GameConfig.NpcFleeSpeed = 10.5 -- 白膜受击后的逃跑速度，studs/秒
GameConfig.NpcFleeDuration = 4.5 -- 受击僵直结束后持续逃跑的时长，秒
GameConfig.NpcFleeReplanSeconds = 0.3 -- 逃跑时重新规划逃跑目标的间隔，秒
GameConfig.NpcLookAroundChance = 0.45 -- 满足驻足条件时选择环顾的概率，0～1
GameConfig.NpcLookAroundDurationMin = 1.5 -- 随机环顾时长下限，秒，≤上限
GameConfig.NpcLookAroundDurationMax = 3.0 -- 随机环顾时长上限，秒，≥下限
GameConfig.IdleAnimation = "rbxassetid://507766666" -- 白膜及自动化角色使用的 R15 待机动画资产 URI
GameConfig.WalkEnterSpeed = 0.65 -- 从待机切入行走的速度阈值，studs/s，应高于退出阈值
GameConfig.WalkExitSpeed = 0.25 -- 从行走回到待机的速度阈值，studs/s，应低于进入阈值以避免低速抖动
GameConfig.MotionFadeSeconds = 0.16 -- 白膜待机、行走和跑步动画切换的淡入淡出时长，秒
GameConfig.HitPosePeakSeconds = 0.05 -- 受击姿势过渡到最大偏转的时长，秒，应短于姿势总时长
GameConfig.HitPoseSeconds = 0.35 -- 第一档受击姿势从起始到恢复的总时长，秒
GameConfig.HitSecondPoseSeconds = 0.45 -- 第二档受击姿势从起始到恢复的总时长，秒
GameConfig.HitHealthSeconds = 1.5 -- 受击白膜头顶血条显示时长，秒
GameConfig.HitPoseAngle = math.rad(24) -- 第一档受击的前后及左右倾斜峰值，运行值为弧度
GameConfig.HitSecondPoseAngle = math.rad(32) -- 第二档受击的前后及左右倾斜峰值，运行值为弧度
GameConfig.HitTwistAngle = math.rad(12) -- 受击时绕垂直轴的扭转峰值，运行值为弧度
GameConfig.HitHeadScale = 0.65 -- 头部相对躯干的反向偏转倍率
GameConfig.HitArmScale = 1.2 -- 手臂相对躯干的反向偏转倍率
GameConfig.HitLimbDelay = 0.025 -- 手臂受击姿势相对躯干的延迟，秒
GameConfig.HitEffectSeconds = 0.18 -- 普通命中闪光、放射线与扩散环的播放时长，秒
GameConfig.HitFinalEffectSeconds = 0.28 -- 击倒闪光、放射线与扩散环的播放时长，秒
GameConfig.HitEffectPoolSize = 12 -- 每个客户端可复用的命中特效实例组上限，组
GameConfig.HitEffectDistance = 80 -- 相机可触发命中特效的最大距离，studs
GameConfig.HitEffectRayCount = 8 -- 每组命中特效的放射线数量，条
GameConfig.HitEffectRingSegments = 16 -- 每组命中特效的扩散环分段数，段
GameConfig.HitEffectRadius = 1.25 -- 普通命中特效计算扩散范围的基准半径，studs
GameConfig.HitFinalEffectScale = 1.45 -- 击倒特效相对普通命中的半径倍率
GameConfig.HitEffectThickness = 0.065 -- 放射线与扩散环的几何厚度，studs
GameConfig.HitRayLengthScale = 0.65 -- 放射线初始长度相对特效基准半径的倍率
GameConfig.HitRayStartRadius = 0.3 -- 放射线起始偏移相对特效基准半径的倍率
GameConfig.HitRingStartRadius = 0.25 -- 扩散环起始半径相对特效基准半径的倍率
GameConfig.HitCameraVerticalScale = 0.5 -- 命中镜头抖动的垂直位移相对水平位移的倍率
GameConfig.HitCameraRollScale = 0.5 -- 命中镜头抖动的横滚角相对俯仰角幅值的倍率
GameConfig.HitFlashColor = Color3.fromRGB(255, 249, 224) -- 命中特效中心闪光颜色
GameConfig.HitRayColor = Color3.fromRGB(255, 194, 66) -- 命中特效放射线和扩散环颜色
GameConfig.HitStopSeconds = 0.045 -- 普通命中时本地挥击动画的短暂停顿时长，秒
GameConfig.HitFinalStopSeconds = 0.07 -- 击倒时本地挥击动画的短暂停顿时长，秒
GameConfig.HitFeedbackWindow = 0.5 -- 旧命中反馈时间窗，秒
GameConfig.HitPredictionLifetime = 2 -- 客户端已撤销的受击预测记录保留时长，秒
GameConfig.HitCameraSeconds = 0.12 -- 普通命中时镜头抖动时长，秒
GameConfig.HitFinalCameraSeconds = 0.18 -- 击倒时镜头抖动时长，秒
GameConfig.HitCameraAngle = math.rad(0.6) -- 普通命中时镜头抖动的基准角幅值，运行值为弧度
GameConfig.HitFinalCameraAngle = math.rad(1) -- 击倒时镜头抖动的基准角幅值，运行值为弧度
GameConfig.HitCameraOffset = 0.06 -- 普通命中时镜头抖动的水平位移峰值，studs
GameConfig.HitFinalCameraOffset = 0.10 -- 击倒时镜头抖动的水平位移峰值，studs
GameConfig.HitCameraFrequency = 32 -- 镜头抖动余弦曲线的角频率，弧度/秒
GameConfig.HitPushDistance = 1.03 -- 普通击退的最大水平路程（stud），沿用开放街道实测中值。
GameConfig.PaintActiveTextureSize = 1024 -- 当前绘制对象的曲面纹理边长，像素，使用正整数
GameConfig.PaintObserverTextureSize = 512 -- 其余可见绘画对象的曲面纹理边长，像素，使用正整数
GameConfig.PaintTextureResidentLimit = 8 -- 客户端保留的曲面绘画纹理数量上限
GameConfig.PaintTextureViewDistance = 80 -- 非当前绘制对象的曲面纹理显示距离上限，studs
GameConfig.PaintRasterBudgetSeconds = 0.004 -- 非当前绘制对象每次推进曲面光栅化的时间预算，秒
GameConfig.PaintActiveRasterBudgetSeconds = 0.010 -- 当前绘制对象每次推进曲面光栅化的时间预算，秒
GameConfig.NpcHitPushSeconds = 0.12 -- 普通受击的物理击退时长，秒
GameConfig.NpcHitStaggerSeconds = 0.8 -- 从命中到开始逃跑的僵直时长，秒，用于保留补击窗口
GameConfig.StunImpulseSpeed = 3 -- 最后一击的受控水平倒地冲量，studs/s
GameConfig.StreetNpcMaxHp = 30 -- 街道白膜生成时的最大生命值，生命值点数
GameConfig.BruteDamage = 10 -- 自动打手单击伤害和白膜受击档位换算基准，生命值点数
GameConfig.StunHits = 3 -- 累计命中次数，无自动苏醒
GameConfig.InteractionRange = 8 -- 工位与物品交互距离，studs
GameConfig.PickupServerRangeBuffer = 3 -- 服务端物品拾取距离同步容差（叠加在 InteractionRange 上，覆盖移动与布娃娃同步延迟），studs
GameConfig.PoolCapacity = 8 -- 旧存放池容量，当前无运行时引用，存放池逻辑容量无限
GameConfig.ShelfCapacity = 6 -- 旧药水架容量，当前无运行时引用，药水架显示上限使用 ShelfVisibleLimit
GameConfig.DefaultPotionQuality = 1 -- 当前唯一品质；点位序号与品质相同，第 1 档用排序后的第一个点
GameConfig.PotionIcon = "rbxassetid://123588533133210" -- 工具栏药水槽图标
GameConfig.ToolbarSlotLimit = 9 -- 底部工具栏可见槽位数
GameConfig.ConversionSeconds = 10 -- 单具身体转化时间，秒
GameConfig.AltarClimaxSeconds = 1.5 -- 炉口聚能收束时长，秒
GameConfig.AltarStrokeHighlight = Color3.fromRGB(255, 28, 198) -- 已画笔迹在完成闪烁及献祭中加亮到的高饱和霓虹品红
GameConfig.PotionReward = 100 -- 每瓶售出时，当前服务器每位资料已就绪的玩家各得的金币
GameConfig.PaintTarget = 0.4 -- 旋转绘制时需完成的可涂表面面积比例，0～1
GameConfig.PaintFlatTarget = 0.6 -- 非旋转绘制的常规覆盖目标比例，0～1
GameConfig.RuneGlyphCount = 3 -- AI 符文字形数量
GameConfig.RuneStampSpacing = 0.27 -- 连续拖动时的表面落印间距，studs
GameConfig.RuneStampSize = 0.38 -- 单枚符文标准落印宽度，studs
GameConfig.RuneMinScale = 0.38 -- 边缘处允许等比缩小的最小比例
GameConfig.RuneBaseColor = Color3.fromRGB(148, 36, 245) -- 符文普通状态浓郁魔力紫
GameConfig.PaintGrid = 8 -- 每个外露面划分为 8×8 个覆盖单元
GameConfig.PaintAssistProgress = 0.9 -- 达到完成进度的 90% 后立即提示缺口
GameConfig.PaintAssistIdleSeconds = 0 -- 达到提示进度后无需停笔等待，立即提示补画
GameConfig.PaintSweepPartCoverage = 0.75 -- 一笔收尾前各部位所需最低覆盖率
GameConfig.BrushRadius = 0.18 -- 笔迹物理半径，studs
GameConfig.PaintAssistTraceRadius = GameConfig.BrushRadius * 1.8 -- 缺口轮廓的取样范围和收尾命中半径，studs
GameConfig.PaintSliceHemisphereMinDot = -0.45 -- 旋转横截面允许落墨的镜头侧点积下限，-1～1，双端共用
GameConfig.PaintBatchInterval = 0.08 -- 客户端笔迹上报间隔，秒
GameConfig.PaintStrokePointBudget = 2048 -- 单身体连续笔划点预算，覆盖数据独立保留
GameConfig.PaintPreviewPoolBudget = 256 -- 客户端绘画格子预览复用池最多保留的图像节点数
GameConfig.PaintLocalSegmentBudget = 8192 -- 单身体本地连续笔迹预算，直线合并后计数
GameConfig.PaintVisualBatchSize = 64 -- 单个笔迹显示数据包容纳的笔段上限，段
GameConfig.PaintVisualPacketsPerTick = 4 -- 客户端单次上传及服务端单次历史回放在让出执行前处理的数据包上限
GameConfig.PaintVisualPacketsPerSecond = 80 -- 服务端对单个绘画会话接收笔迹显示数据包的限额，包/秒
GameConfig.PaintVisualRetrySeconds = 1 -- 笔迹显示数据包未收到确认时的重发间隔，秒
GameConfig.PaintCoverageRetrySeconds = 0.25 -- 覆盖进度包未确认时的快速重发间隔，秒
GameConfig.PaintVisualSamplePixels = 3 -- 每帧屏幕路径补采样，不跟随网络频率
GameConfig.PaintVisualSamplesPerFrame = 256 -- 客户端逐帧补采样时允许的插值步数上限
GameConfig.PaintVisualWidth = GameConfig.BrushRadius * 2 -- 显示与覆盖共用的笔刷直径，studs，由 BrushRadius 推导
GameConfig.PaintCoverageBatchSize = 128 -- 单个绘画覆盖进度数据包容纳的采样点上限，点
GameConfig.PaintEllipsoidScale = 0.96 -- 旋转绘画 3D 椭圆体限制区域相对白膜半尺寸的缩放比例
GameConfig.PaintSurfacePixels = 128 -- 每 stud 的表面画布像素
GameConfig.PaintDrawMaxSpeedPixels = 550 -- 基准视口短边为 1080 像素时落笔绘画的画笔最大移动速度，像素/秒；不大于 0 时关闭限速
GameConfig.PaintDrawFollowResponse = 18 -- 落笔绘画时画笔向真实光标平滑追随的指数速率，1/秒；不大于 0 时不做额外指数阻尼
GameConfig.PaintDrawFreeFollowResponse = 28 -- 落笔但未命中未绘制符文（已画区域/非符文区/空白区）时向光标快速平滑追随的指数速率，1/秒；不大于 0 时直接对齐
GameConfig.PaintDeadzonePixels = 1.5 -- 基准视口短边为 1080 像素时的拖动死区半径，像素
GameConfig.PaintAngularSpeed = 10 -- 拖动旋转白膜的目标角速度上限，弧度/秒
GameConfig.PaintRotationResponse = 30 -- 旋转角速度向目标值收敛的指数速率，1/秒，应大于 0
GameConfig.PaintCameraSeconds = 0.22 -- 绘画镜头进入与离开机位的过渡时长，秒
GameConfig.SaveInterval = 30 -- 保存及续租间隔，秒
GameConfig.LeaseSeconds = 120 -- 存档会话有效期，秒
GameConfig.MaximumCoins = 9007199254740000 -- 保持整数精确的金币上限
GameConfig.NpcRunAnimation = "rbxassetid://507767714" -- 标准 R15 跑步动画
GameConfig.WalkAnimation = "rbxassetid://507777826" -- Roblox 标准 R15 行走动画
GameConfig.NpcHitStaggerAnimation = "rbxassetid://129657872289214" -- 白膜受击僵直期间播放的 R15 循环晃动动画资产 URI（留空时退回程序末态保持）
GameConfig.NpcHitStaggerFade = 0.08 -- 白膜受击僵直动画淡入淡出时长，秒
GameConfig.PaintLiePitch = math.pi / 2 -- 仰卧绕 X 轴的转角，面朝上、头朝世界 +Z
GameConfig.PaintCameraHeight = 10.5 -- 绘制镜头到台面锚点的距离，studs
GameConfig.PaintMediumBatchCameraHeight = 13.5 -- 同时绘制 2～3 具白膜时相机到台面锚点的距离，studs
GameConfig.PaintLargeBatchCameraHeight = 15.5 -- 同时绘制 4 具及以上白膜时相机到台面锚点的距离，studs
GameConfig.PaintCameraTilt = math.rad(35) -- 绘画相机相对正上方朝牌子一侧（世界 -Z）倾斜的角度，运行值为弧度
GameConfig.PaintCameraOffset = Vector3.new(0, math.cos(GameConfig.PaintCameraTilt), -math.sin(GameConfig.PaintCameraTilt)) -- 相对台面锚点的单位偏移，再乘对应距离
GameConfig.PaintCameraRight = Vector3.new(-1, 0, 0) -- 画面右侧的世界朝向（脚在右、头在左）
GameConfig.PaintCameraUp = Vector3.new(0, math.sin(GameConfig.PaintCameraTilt), math.cos(GameConfig.PaintCameraTilt)) -- 画面上方的世界朝向（台子远处、牌子在画面下方）
GameConfig.PaintFlySeconds = 1.2 -- 画完后飞向祭坛的时长，秒
GameConfig.PaintFlyHeight = 6 -- 飞向祭坛的弧线抬升，studs
GameConfig.PaintRotationEnabled = false -- 绘画台白膜旋转开关；关闭时保持仰卧躺平朝向不旋转
GameConfig.PaintPhysicsEnabled = false -- 绘画台白膜物理开关；关闭时全身锚定固定身躯与四肢
GameConfig.PaintAutoFlipProgress = 0.5 -- 躺平绘制模式触发自动翻面的总进度阈值，0～1
GameConfig.PaintFlipSeconds = 0.55 -- 自动翻面动画时长，秒
GameConfig.PaintFlipLiftHeight = 0.85 -- 自动翻面过程中的垂直抬升峰值，studs
GameConfig.PaintFlipFlashSeconds = 0.24 -- 旧自动翻面笔迹闪烁时长，秒，当前无运行时引用
GameConfig.PaintFlipFlashBrightness = 0.65 -- 旧自动翻面闪烁峰值亮度，0～1，当前无运行时引用
GameConfig.SessionOnlyEconomy = true -- 本局化经济：进服金币归零，写库时金币固定归零
GameConfig.PoolVisibleLimit = 22 -- 存放池可见白膜实体上限，超出部分落地融入后转为逻辑计数
GameConfig.ChuteVisibleLimit = 14 -- 快速通道落料区可见白膜实体上限，超出部分落地融入后转为逻辑计数
GameConfig.KinematicCageEnabled = true -- 存放池与落料区纯运动学堆叠与客户端四肢弹簧开关
GameConfig.ShelfVisibleLimit = 6 -- 手动药水架每档瓶身实体渲染上限，逻辑容量无限
GameConfig.AutoRuneSeconds = 2.0 -- A03 自动符文台单具画符节拍，秒
GameConfig.AutoChuteSettleSpeed = 3.0 -- 落料池判定落稳的速度上限，studs/s
GameConfig.AutoChuteDwellSeconds = 0.65 -- 落稳后在落料池停留展示的最短时长，秒
GameConfig.AutoChuteMaxSettleWaitSeconds = 2.0 -- 落料池防堆叠卡死的兜底等待上限，秒
GameConfig.AutoRuneIntakeSeconds = 0.50 -- 落料池滑入绘画床的牵引过渡时长（包含在 2.0s 周期前段），秒
GameConfig.AutoIntakeQueueLimit = 2 -- 轨道 1 平段进料排队槽位数
GameConfig.AutoIntakeEntrySeconds = 0.35 -- 落料池低弧落入轨道 1 平段的过渡时长，秒
GameConfig.AutoIntakeShiftSeconds = 0.30 -- 轨道 1 平段排队前移补位的滑移时长，秒
GameConfig.AutoRampToOutputSeconds = 0.85 -- 绘画床沿斜坡爬升至摆放平台的过渡时长，秒
GameConfig.AutoOutputShiftSeconds = 0.30 -- 摆放平台排队前移补位的滑移时长，秒
GameConfig.AutoTransferToPassSeconds = 1.0 -- 白膜从符文出料垫移到通过装置的过渡时长，秒
GameConfig.AutoTransferAlignSeconds = 0.3 -- 通过装置上的白膜原地对齐入炉方向的时长，秒
GameConfig.AutoTransferLightSeconds = 0.35 -- 通过装置检测灯亮起的时长，秒
GameConfig.AutoTransferLightBrightness = 1.6 -- 通过装置检测灯的亮度属性值
GameConfig.AutoTransferLightRange = 9.0 -- 柔化后的检测灯照射半径，studs
GameConfig.AutoTransferLightColor = Color3.fromRGB(165, 110, 255) -- 柔化后的检测灯霓虹紫色调
GameConfig.AutoTransferToFurnaceSeconds = 0.9 -- 白膜从通过装置移到炼化炉内的过渡时长，秒
GameConfig.AutoSmelterSeconds = 2.5 -- A04 自动炼化台单具炼化节拍，秒
GameConfig.AutoSoundMaxDistance = 48 -- 自动化空间音效触发距离上限，studs
GameConfig.AutoQueueVisibleLimit = 6 -- 自动线符文出料垫/自动药水架场景实体渲染上限（FastChuteLanding 已取消渲染上限）
GameConfig.UnlockPadTriggerRadius = 2.4 -- 踩踏解锁底盘水平判定半径，studs
GameConfig.UnlockPadHeightTolerance = 5.5 -- 踩踏解锁底盘垂直高度容差，studs
GameConfig.AutoPaintedColor = Color3.fromRGB(196, 152, 255) -- 旧自动画符白膜整身染色，当前无运行时引用
GameConfig.BruteWalkSpeed = 8 -- A01/A02 地狱打手巡逻与搬运移动速度（studs/s）
GameConfig.BruteHitInterval = 0.65 -- A01/A02 地狱打手近战击打节拍，秒
GameConfig.BruteHitRange = 6.5 -- A01/A02 地狱打手近战攻击距离，studs
GameConfig.BrutePickupRange = 3.2 -- A01/A02 地狱打手靠近至可伸手拾取白膜的距离，studs
GameConfig.BruteLiftDuration = 0.62 -- A01/A02 地狱打手俯身提起白膜并落肩的过渡时长，秒
GameConfig.BruteDropDuration = 0.3 -- A01/A02 地狱打手向快速通道井口投料时长，秒
GameConfig.AutoClerkWalkSpeed = 8 -- A05 自动售货员搬运移动速度（studs/s）
GameConfig.AutoClerkPickupRange = 4.0 -- A05 自动售货员在自动药水架取货距离，studs
GameConfig.AutoClerkSubmitRange = 5.0 -- A05 自动售货员在召唤法阵提交距离，studs
GameConfig.AgentRootHeight = 3.01 -- R15 AI 代理根节点相对地面的标准站立高度，studs

GameConfig.CarryVisibleLimit = 20 -- 单玩家携带堆栈保留的可见白膜实体上限，超出部分计入逻辑数量
GameConfig.ExpandedStreet = { -- 扩展街区预留配置，当前无运行时引用
	population = 18, -- 预留的扩展街区白膜目标数量，具
	spawnInterval = 2, -- 预留的扩展街区补充白膜间隔，秒
	maximumBodies = 60, -- 预留的扩展街区白膜总量上限，具
	citizenHP = 30 -- 预留的扩展街区白膜最大生命值，生命值点数
}
GameConfig.Sprint = { -- 玩家冲刺体力、状态同步与服务端移动校验参数
	stamina = 100, -- 满体力值，点
	drainPerSecond = 25, -- 冲刺时每秒消耗的体力点数
	recoverPerSecond = 20, -- 允许恢复后每秒恢复的体力点数
	recoverDelay = 0.6, -- 结束冲刺至开始恢复体力的等待时长，秒
	restartStamina = 20, -- 体力耗尽后允许再次冲刺的最低体力值，点
	replicationInterval = 0.1, -- 服务端同步冲刺体力等状态的间隔，秒
	speedCheckInterval = 0.2, -- 服务端检查移动距离的间隔，秒
	speedTolerance = 3, -- 服务端移动校验允许的额外速度，studs/s
	distanceTolerance = 7, -- 服务端移动校验可积累的距离余量上限，studs
}

GameConfig.NpcRvoRadius = 1.8 -- 街道白膜在 RVO 避障模拟中的水平占位半径，studs
GameConfig.NpcRvoTimeHorizon = 1.6 -- RVO 预测与其他角色及障碍冲突的时间范围，秒
GameConfig.NpcRvoMaxNeighbours = 10 -- 每个 RVO 代理计算避让时考虑的邻居数上限
GameConfig.NpcRvoSymmetryBias = 0.15 -- RVO 对称相遇时打破僵持的转向偏置角，弧度
GameConfig.NpcDynamicObstacleRadius = 2.0 -- 街道 RVO 中玩家及自动化角色的动态障碍代理半径，studs
GameConfig.NpcDownedBodyRadius = 2.2 -- 街道倒地白膜在 RVO 中的障碍代理半径，studs
GameConfig.NpcTargetMinSpacing = 7.0 -- 挑选闲逛目标时与其他目标保持的优选间距，studs
GameConfig.NpcTargetCandidateCount = 10 -- 每次寻找闲逛目标位置的候选采样数
GameConfig.NpcStrollMinDistance = 12.0 -- 挑选闲逛目标时希望角色至少移动的距离，studs
GameConfig.NpcPoiChance = 0.30 -- 选取新闲逛目标时尝试前往街道兴趣点的概率，0～1
GameConfig.NpcPoiDurationMin = 2.5 -- 到达兴趣点后随机驻足时长下限，秒，≤上限
GameConfig.NpcPoiDurationMax = 4.5 -- 到达兴趣点后随机驻足时长上限，秒，≥下限
GameConfig.NpcPoiCooldownSeconds = 10.0 -- 街道兴趣点释放后再次可被选中的冷却时长，秒
GameConfig.NpcPanicRadius = 16.0 -- 受击或倒地事件惊扰附近白膜的范围半径，studs
GameConfig.NpcPanicSpeed = 11.0 -- 被附近事件惊扰时的逃跑速度，studs/s
GameConfig.NpcPanicDurationMin = 2.2 -- 随机惊慌逃跑时长下限，秒，≤上限
GameConfig.NpcPanicDurationMax = 3.0 -- 随机惊慌逃跑时长上限，秒，≥下限
GameConfig.NpcStuckSeconds = 1.2 -- 持续移动受阻后判定为卡住并重新选路的时间阈值，秒
GameConfig.NpcCrowdStepInterval = 0.05 -- 街道人群 RVO 模拟的更新步长，秒

GameConfig.NpcFaceHitSeconds = 0.6 -- 白膜 NPC 受击瞬间痛苦表情持续时长，秒
GameConfig.NpcFaceTransitionSeconds = 0.3 -- 白膜表情切换交叉淡入淡出时长，秒
GameConfig.NpcFaceTremorSeconds = 0.24 -- 白膜绘画表情切换时 FaceShell 自身微颤时长，秒
GameConfig.NpcFaceTremorOffset = 0.022 -- 白膜绘画表情切换时 FaceShell 局部偏移幅值，studs
GameConfig.NpcFaceTremorRoll = 0.08 -- 白膜绘画表情切换时 FaceShell 局部滚转幅值，弧度
GameConfig.NpcFacePaintingThresholds = { -- 绘画进度对应的表情阶段阈值（0~1，按序递增）
	Panic = 1 / 3, -- ≥ 33.3% 切换为惊恐慌张
	Numb = 2 / 3, -- ≥ 66.7% 切换为彻底生无可恋
}
GameConfig.NpcFaceTextures = { -- 街道白膜各表现状态使用的面部纹理资产 URI
	Normal = "rbxassetid://78350979935544", -- 正常闲逛或待机时的面部纹理
	Panic = "rbxassetid://139784704663645", -- 惊慌或逃跑时的面部纹理
	Hit = "rbxassetid://109580485818132", -- 受击时的面部纹理
	Stunned = "rbxassetid://77684885960227", -- 昏倒时的面部纹理
	Painting = "rbxassetid://131720148652101", -- 画符阶段 1（0%~33%）无语冷汗的面部纹理
	PaintingPanic = "rbxassetid://83467318617114", -- 画符阶段 2（33%~66%）惊恐慌张的面部纹理
	PaintingNumb = "rbxassetid://106926481235759", -- 画符阶段 3（66%~100%）生无可恋的面部纹理
}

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

export type RuneTotemEntry = {
	enabled: boolean,
	id: string,
	maskTextureUri: string,
	completeThreshold: number,
	partMinCoverage: number,
	effects: RuneTotemEffects,
	brush: RuneTotemBrush,
}

-- 覆盖某项时传入完整效果配置，如 MakeRuneTotemEffects({ strokeSound = { enabled = false, name = "PaintStroke" } })。
-- 透明度及强度为 0～1，时长单位为秒，音效名对应 ReplicatedStorage.Sounds 下的模板。
local function MakeRuneTotemEffects(overrides: EffectOverrides?): RuneTotemEffects
	local custom: EffectOverrides = overrides or {}
	return {
		guide = custom.guide or { -- 未激活图腾的绘制引导
			enabled = true, -- 是否显示未激活图腾的引导
			color = Color3.fromRGB(226, 192, 243), -- 未激活图腾引导的颜色
			opacity = 0.40 -- 未激活引导的不透明度，0～1
		},
		strokeFlash = custom.strokeFlash or { -- 玩家落笔时的闪烁效果
			enabled = true, -- 是否启用落笔闪烁
			intensity = 0.42, -- 落笔闪烁的强度，0～1
			seconds = 0.22 -- 落笔闪烁持续时长，秒，0 时关闭
		},
		completionFlash = custom.completionFlash or { -- 图腾覆盖达标时的闪烁效果
			enabled = true, -- 是否启用达标闪烁
			intensity = 1, -- 达标闪烁的强度，0～1
			seconds = 0.35 -- 达标闪烁持续时长，秒，0 时关闭
		},
		strokeSound = custom.strokeSound or { -- 玩家落笔时的音效
			enabled = true, -- 是否播放落笔音效
			name = "PaintStroke" -- 落笔音效在 ReplicatedStorage.Sounds 下的模板名
		},
		completionSound = custom.completionSound or { -- 图腾覆盖达标时的音效
			enabled = true, -- 是否播放达标音效
			name = "PaintComplete" -- 达标音效在 ReplicatedStorage.Sounds 下的模板名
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

-- 图腾 ID 与烘焙位图的键一致；启用开关只影响新批次随机抽取。
-- completeThreshold 为总覆盖率，partMinCoverage 为每个有效部位的最低覆盖率（均为 0～1，客户端和服务端共用）。
GameConfig.RuneTotems = { -- 画符图腾目录及手动模式的选择规则
	randomEnabled = true, -- 手动画符首次开画从启用的图腾随机抽取；关闭时使用默认图腾。
	defaultId = "DemonEye_01", -- 固定模式、自动化产线及缺省图腾 ID。
	entries = { -- 全部可按 ID 查询的图腾，条目 ID 必须唯一
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "DemonEye_01", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://137255835821584", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(198, 107, 255)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "AstralAbyss", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://132132377004794", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(167, 110, 255)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "BloodMoon", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://105450924002088", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(255, 66, 88)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "BoneStitch", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://110697970030403", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(255, 81, 153)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "FrostRift", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://73483244092907", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(70, 185, 255)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "GoldenCovenant", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://127344542601361", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(255, 179, 64)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "IndigoPuppet", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://74665638705809", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(105, 96, 255)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
		{
			enabled = true, -- 是否参与新批次的随机抽取
			id = "VenomHex", -- 图腾唯一标识，与预烘焙位图的键一致
			maskTextureUri = "rbxassetid://82098213806973", -- 客户端用于呈现图腾引导和填充的遮罩纹理资产 URI
			completeThreshold = 0.9, -- 自动补满所需的总覆盖率，0～1
			partMinCoverage = 0.85, -- 自动补满所需的每个有效部位最低覆盖率，0～1
			effects = MakeRuneTotemEffects(), -- 该图腾的引导、闪烁和音效配置，使用默认效果
			brush = MakeRuneTotemBrush(Color3.fromRGB(104, 233, 74)), -- 笔尖主题色和落笔脉冲配置，脉冲使用默认参数
		},
	} :: { RuneTotemEntry }
}
GameConfig.RuneGlowColor = Color3.fromRGB(220, 70, 255) -- 激活态粉紫柔和外晕颜色
GameConfig.RuneCoreColor = Color3.fromRGB(255, 232, 255) -- 激活态亮白紫芯颜色
GameConfig.RuneCompleteTremorSeconds = 0.30 -- 100% 仪式身体微颤时长，秒
GameConfig.RuneCompleteTremorAmplitude = 0.045 -- 100% 仪式身体微颤幅度，studs
GameConfig.RuneCompleteSigilSeconds = 0.45 -- 100% 仪式桌面法阵亮起时长，秒
GameConfig.RuneCompleteBurstSeconds = 0.42 -- 100% 仪式胸口强光爆发时长，秒

-- 枪械战斗与弹道配置
GameConfig.BulletSpeed = 160 -- 子弹飞行速度，studs/s
GameConfig.BulletHitboxHeight = 6 -- 弹道扫掠盒垂直高度，studs（避免跨楼层误击）
GameConfig.BulletMaxLifetime = 2.5 -- 子弹最大存活时长，秒
GameConfig.BulletFireIntervalTolerance = 0.85 -- 服务端射击冷却最短间隔相对武器表发射间隔的倍率，用于容纳网络抖动
GameConfig.BulletPendingLifetime = 4.0 -- 服务端待验证子弹记录保留时长，秒
GameConfig.BulletServerRangeBuffer = 16 -- 服务端命中射程容差缓冲，studs
GameConfig.BulletMuzzleOriginTolerance = 14 -- 服务端枪口起点距角色根节点允许最大偏差，studs
GameConfig.ShootAimAssistAroundRadius = 5 -- 射击辅助瞄准：玩家周围全向半径，studs
GameConfig.ShootAimAssistFanHalfAngleDegrees = 15 -- 射击辅助瞄准：前方扇形半角，度
GameConfig.TouchGunCameraOffset = Vector3.new(2, 2, 0) -- 触屏持枪时角色相机的本地偏移，studs
GameConfig.ShootSoundFadeOutSpeed = 5 -- 松手后循环枪声每秒衰减的初始音量倍数
GameConfig.ExplosionEffectScaleDivisor = 10 -- 榴弹爆炸特效基准缩放半径，studs
GameConfig.GunStrafe = {
	maxYawDegrees = 75, -- 下半身相对瞄准方向的最大水平偏转角，度
	enterReverseDegrees = 105, -- 进入倒退步态的相对移动夹角阈值，度（大于此值切入倒退）
	exitReverseDegrees = 80, -- 退出倒退步态的相对移动夹角阈值，度（小于此值切回正向，构成滞回防抖）
	turnRate = 18, -- 移动转向时的指数平滑速率，1/s（约 0.08~0.12s 到位）
	returnRate = 14, -- 停步或滞空回正时的指数平滑速率，1/s
	localMoveThreshold = 0.05, -- 本地玩家判定为移动中的最小 MoveDirection 长度
	remoteSpeedThreshold = 1.0, -- 远端玩家判定为移动中的最小水平速度，studs/s
}

-- 近战武器挥击判定参数
GameConfig.MeleeSwingConeDot = 0.15 -- 近战挥击前方扇形判定点积下限，-1～1
GameConfig.MeleeSwingTrailSeconds = 0.22 -- 木棍挥击时棒尖拖尾开启时长，秒
GameConfig.MeleeHitboxHeight = 6 -- 近战挥击垂直高度容差，studs（避免跨楼层误击）
GameConfig.MeleeCloseHitRadius = 2.8 -- 近战贴脸全向保底命中半径，studs

-- R6 自动化打手标准动画资产
GameConfig.R6IdleAnimation = "rbxassetid://180435571" -- Roblox 标准 R6 待机动画
GameConfig.R6WalkAnimation = "rbxassetid://180426354" -- Roblox 标准 R6 行走动画
GameConfig.R6ToolHoldAnimation = "rbxassetid://182393478" -- Roblox 标准 R6 持枪抬臂动画
GameConfig.R6ToolSlashAnimation = "rbxassetid://129967390" -- 地狱打手木棍挥击动画
GameConfig.R6BodyCarryAnimation = "rbxassetid://80288880701579" -- 预留 R6 打手左手徒手扛人动画资产（非空时生效）

return GameConfig
