-- 只读强类型游戏配置表查询层：统一加载、校验、索引并冻结配置子模块
--!strict
local Config = require(script.Parent.GameConfig)
local rawWeapons = require(script.Parent.GameConfig.WeaponData) :: { { [string]: unknown } }
local rawCarryTools = require(script.Parent.GameConfig.CarryToolData) :: { { [string]: unknown } }
local rawBruteWeapons = require(script.Parent.GameConfig.BruteWeaponData) :: { { [string]: unknown } }
local rawBruteCarryTools = require(script.Parent.GameConfig.BruteCarryToolData) :: { { [string]: unknown } }
local rawAbilities = require(script.Parent.GameConfig.PersonalAbilityData) :: { { [string]: unknown } }
local rawFacilities = require(script.Parent.GameConfig.AutomationFacilityData) :: { { [string]: unknown } }
local rawBulletPassives = require(script.Parent.GameConfig.BulletPassiveData) :: { { [string]: unknown } }
local rawWhiteBodies = require(script.Parent.GameConfig.WhiteBodyData) :: { { [string]: unknown } }

export type UpgradeCategory = "runeRange" | "runeBatch" | "sellBonus" | "weapon" | "carryTool"
export type BruteUpgradeCategory = "weapon" | "carryTool"

export type WeaponConfig = {
	id: number,
	level: number,
	star: number,
	maxStar: number,
	groupKey: string,
	name_t: string,
	model: string,
	weaponType: string,
	cost: number,
	damage: number,
	fireInterval: number,
	range: number,
	bulletModel: string,
	knockback: number,
	pelletHalfCount: number,
	spreadAngle: number,
	extraDamageRatio: number,
	explosionRadius: number,
	passiveFire: number,
	passiveFreeze: number,
	passiveLightning: number,
	passivePierce: number,
	passiveOverload: number,
	passiveIonCannon: number,
	headshotMultiplier: number,
	idleAnim: string,
	shootAnim: string,
	equipSound: string,
	shootSounds: { string },
	icon: string,
}

export type CarryToolConfig = {
	id: number,
	level: number,
	star: number,
	maxStar: number,
	groupKey: string,
	name_t: string,
	model: string,
	previewModel: string,
	cost: number,
	capacity: number,
	icon: string,
}

export type RuneRangeConfig = {
	id: number,
	level: number,
	cost: number,
	runeRangeBonus: number,
}

export type RuneBatchConfig = {
	id: number,
	level: number,
	cost: number,
	runeBatch: number,
}

export type SellBonusConfig = {
	id: number,
	level: number,
	cost: number,
	sellBonus: number,
}

export type PersonalAbilityConfig = {
	id: number,
	category: "runeRange" | "runeBatch" | "sellBonus",
	level: number,
	cost: number,
	runeRangeBonus: number,
	runeBatch: number,
	sellBonus: number,
}

export type AutomationFacilityConfig = {
	id: number,
	order: number,
	name_t: string,
	desc_t: string,
	cost: number,
	prerequisite: number?,
	padName: string,
}

export type BulletPassiveConfig = {
	id: number,
	passiveType: string,
	level: number,
	duration: number,
	effectDuration: number,
	tickInterval: number,
	damageRatio: number,
	damageBonus: number,
	slowFactor: number,
	maxJumps: number,
	jumpRadius: number,
	hitRadiusBonus: number,
	decayRate: number,
	minRatio: number,
	fireRateBonus: number,
}

export type WhiteBodyConfig = {
	id: number,
	code: string,
	name_t: string,
	model: string,
	spawnWeight: number,
	maxHp: number,
	sellPrice: number,
	crystalColorHex: string,
	crystalColor: Color3,
}

local GameData = {}

GameData.DefaultWhiteBodyId = 1

GameData.FacilityId = table.freeze({
	FastChute = 1,
	Brute1 = 2,
	Brute2 = 3,
	AutoRune = 4,
	AutoSmelter = 5,
	AutoClerk = 6,
})

local personalUpgradeOrder: { UpgradeCategory } = table.freeze({
	"runeRange",
	"runeBatch",
	"sellBonus",
	"weapon",
	"carryTool",
} :: { UpgradeCategory })

local bruteUpgradeOrder: { BruteUpgradeCategory } = table.freeze({
	"weapon",
	"carryTool",
} :: { BruteUpgradeCategory })

local function AsNumber(row: { [string]: unknown }, key: string, context: string): number
	local value = row[key]
	assert(typeof(value) == "number" and value == value, context .. "." .. key .. " must be a number")
	return value
end

local function AsPositiveInt(row: { [string]: unknown }, key: string, context: string): number
	local value = AsNumber(row, key, context)
	assert(value >= 1 and value % 1 == 0, context .. "." .. key .. " must be a positive integer")
	return value
end

local function AsNonNegativeInt(row: { [string]: unknown }, key: string, context: string): number
	local value = AsNumber(row, key, context)
	assert(value >= 0 and value % 1 == 0, context .. "." .. key .. " must be a non-negative integer")
	return value
end

local function AsOptionalNonNegativeInt(row: { [string]: unknown }, key: string, context: string): number
	local value = row[key]
	if value == nil then
		return 0
	end
	assert(typeof(value) == "number" and value == value and value >= 0 and value % 1 == 0, context .. "." .. key .. " must be a non-negative integer")
	return value
end

local function AsOptionalNumber(row: { [string]: unknown }, key: string, defaultValue: number, context: string): number
	local value = row[key]
	if value == nil then
		return defaultValue
	end
	assert(typeof(value) == "number" and value == value and value >= 0, context .. "." .. key .. " must be a non-negative number")
	return value
end

local function AsString(row: { [string]: unknown }, key: string, context: string): string
	local value = row[key]
	assert(typeof(value) == "string", context .. "." .. key .. " must be a string")
	return value
end

local function AsAssetId(row: { [string]: unknown }, key: string, context: string): string
	local value = AsString(row, key, context)
	assert(string.sub(value, 1, 13) == "rbxassetid://", context .. "." .. key .. " must be an asset id")
	return value
end

local function AsBoolean(row: { [string]: unknown }, key: string, context: string): boolean
	local value = row[key]
	assert(typeof(value) == "boolean", context .. "." .. key .. " must be a boolean")
	return value
end

-- 离线测试没有 DataModel；缺模板或资产 ID 时返回空列表由预加载跳过。
local function ReadGunPresentation(modelName: string): (string, string, string, { string })
	local idleAnim, shootAnim, equipSound = "", "", ""
	local shootSounds: { string } = {}
	local ok = pcall(function(): ()
		local replicated = game:GetService("ReplicatedStorage")
		local models = replicated:FindFirstChild("Models")
		local weapons = if models then models:FindFirstChild("Weapons") else nil
		local tool = if weapons then weapons:FindFirstChild(modelName) else nil
		if not tool then
			return
		end
		local animFolder = tool:FindFirstChild("Animations")
		if animFolder then
			local idle = animFolder:FindFirstChild("Idle")
			if idle and idle:IsA("Animation") and idle.AnimationId ~= "" then
				idleAnim = idle.AnimationId
			end
			local shoot = animFolder:FindFirstChild("Shoot")
			if shoot and shoot:IsA("Animation") and shoot.AnimationId ~= "" then
				shootAnim = shoot.AnimationId
			end
		end
		local handle = tool:FindFirstChild("Handle")
		local soundsAttachment = if handle then handle:FindFirstChild("SoundsAttachment") else nil
		if soundsAttachment then
			local equip = soundsAttachment:FindFirstChild("EquipSound")
			if equip and equip:IsA("Sound") and equip.SoundId ~= "" then
				equipSound = equip.SoundId
			end
			for _, child in soundsAttachment:GetChildren() do
				if child:IsA("Sound") and child ~= equip and child.SoundId ~= "" then
					table.insert(shootSounds, child.SoundId)
				end
			end
		end
	end)
	if not ok then
		return "", "", "", table.freeze({})
	end
	return idleAnim, shootAnim, equipSound, table.freeze(shootSounds)
end

local function BuildWeaponTable(rawTable: { { [string]: unknown } }, label: string): ({ WeaponConfig }, { [number]: WeaponConfig }, { [string]: number }, { [string]: boolean })
	local byLevel: { WeaponConfig } = {}
	local byId: { [number]: WeaponConfig } = {}
	local levelByModel: { [string]: number } = {}
	local knownModels: { [string]: boolean } = {}
	local maxStarByGroup: { [string]: number } = {}
	local draftItems: { WeaponConfig } = {}
	for index, row in rawTable do
		local context = label .. "[" .. tostring(index) .. "]"
		local id = AsPositiveInt(row, "id", context)
		local star = AsPositiveInt(row, "star", context)
		local nameText = AsString(row, "name_t", context)
		local modelName = AsString(row, "model", context)
		local weaponType = AsString(row, "weaponType", context)
		local fireInterval = AsNumber(row, "fireInterval", context)
		local range = AsNumber(row, "range", context)
		local bulletModel = AsString(row, "bulletModel", context)
		local pelletHalfCount = AsNonNegativeInt(row, "pelletHalfCount", context)
		assert(weaponType ~= "", context .. ".weaponType must not be empty")
		assert(fireInterval > 0, context .. ".fireInterval must be > 0")
		assert(range > 0, context .. ".range must be > 0")
		assert(weaponType == "Melee" or bulletModel ~= "", context .. ".bulletModel must not be empty")
		assert(modelName ~= "", context .. ".model must not be empty")
		local groupKey = modelName .. "|" .. nameText
		local prevMax = maxStarByGroup[groupKey] or 0
		if star > prevMax then
			maxStarByGroup[groupKey] = star
		end
		local idleAnim, shootAnim, equipSound, shootSounds = ReadGunPresentation(modelName)
		local item: WeaponConfig = {
			id = id,
			level = AsPositiveInt(row, "level", context),
			star = star,
			maxStar = star,
			groupKey = groupKey,
			name_t = nameText,
			model = modelName,
			weaponType = weaponType,
			cost = AsNumber(row, "cost", context),
			damage = AsNumber(row, "damage", context),
			fireInterval = fireInterval,
			range = range,
			bulletModel = bulletModel,
			knockback = AsNumber(row, "knockback", context),
			pelletHalfCount = pelletHalfCount,
			spreadAngle = AsNumber(row, "spreadAngle", context),
			extraDamageRatio = AsNumber(row, "extraDamageRatio", context),
			explosionRadius = AsNumber(row, "explosionRadius", context),
			passiveFire = AsOptionalNonNegativeInt(row, "passiveFire", context),
			passiveFreeze = AsOptionalNonNegativeInt(row, "passiveFreeze", context),
			passiveLightning = AsOptionalNonNegativeInt(row, "passiveLightning", context),
			passivePierce = AsOptionalNonNegativeInt(row, "passivePierce", context),
			passiveOverload = AsOptionalNonNegativeInt(row, "passiveOverload", context),
			passiveIonCannon = AsOptionalNonNegativeInt(row, "passiveIonCannon", context),
			headshotMultiplier = AsOptionalNumber(row, "headshotMultiplier", 1.0, context),
			idleAnim = idleAnim,
			shootAnim = shootAnim,
			equipSound = equipSound,
			shootSounds = shootSounds,
			icon = AsAssetId(row, "icon", context),
		}
		assert(byId[item.id] == nil, context .. ".id duplicate")
		byId[item.id] = item
		knownModels[item.model] = true
		local prevModelLevel = levelByModel[item.model]
		if prevModelLevel == nil or item.level < prevModelLevel then
			levelByModel[item.model] = item.level
		end
		table.insert(draftItems, item)
	end
	table.sort(draftItems, function(a: WeaponConfig, b: WeaponConfig): boolean
		return a.level < b.level
	end)
	assert(#draftItems >= 1, label .. " must not be empty")
	for i, item in draftItems do
		assert(item.level == i, label .. " levels must be contiguous from 1")
		item.maxStar = maxStarByGroup[item.groupKey] or item.star
		local frozen = table.freeze(item)
		byLevel[i] = frozen
		byId[frozen.id] = frozen
	end
	return table.freeze(byLevel), table.freeze(byId), table.freeze(levelByModel), table.freeze(knownModels)
end

local function BuildCarryToolTable(rawTable: { { [string]: unknown } }, label: string): ({ CarryToolConfig }, { [number]: CarryToolConfig })
	local byLevel: { CarryToolConfig } = {}
	local byId: { [number]: CarryToolConfig } = {}
	local maxStarByGroup: { [string]: number } = {}
	local draftItems: { CarryToolConfig } = {}
	for index, row in rawTable do
		local context = label .. "[" .. tostring(index) .. "]"
		local id = AsPositiveInt(row, "id", context)
		local star = AsPositiveInt(row, "star", context)
		local nameText = AsString(row, "name_t", context)
		local modelName = AsString(row, "model", context)
		local previewModel = AsString(row, "previewModel", context)
		local groupKey = (if modelName ~= "" then modelName else previewModel) .. "|" .. nameText
		local prevMax = maxStarByGroup[groupKey] or 0
		if star > prevMax then
			maxStarByGroup[groupKey] = star
		end
		local item: CarryToolConfig = {
			id = id,
			level = AsPositiveInt(row, "level", context),
			star = star,
			maxStar = star,
			groupKey = groupKey,
			name_t = nameText,
			model = modelName,
			previewModel = previewModel,
			cost = AsNumber(row, "cost", context),
			capacity = AsNumber(row, "capacity", context),
			icon = AsAssetId(row, "icon", context),
		}
		assert(byId[item.id] == nil, context .. ".id duplicate")
		byId[item.id] = item
		table.insert(draftItems, item)
	end
	table.sort(draftItems, function(a: CarryToolConfig, b: CarryToolConfig): boolean
		return a.level < b.level
	end)
	assert(#draftItems >= 1, label .. " must not be empty")
	for i, item in draftItems do
		assert(item.level == i, label .. " levels must be contiguous from 1")
		item.maxStar = maxStarByGroup[item.groupKey] or item.star
		local frozen = table.freeze(item)
		byLevel[i] = frozen
		byId[frozen.id] = frozen
	end
	return table.freeze(byLevel), table.freeze(byId)
end

-- 武器表索引
local weaponsByLevel, weaponsById, weaponLevelByModel, knownWeaponModels = BuildWeaponTable(rawWeapons, "WeaponData")
local bruteWeaponsByLevel, bruteWeaponsById = BuildWeaponTable(rawBruteWeapons, "BruteWeaponData")

-- 背包表索引
local carryToolsByLevel, carryToolsById = BuildCarryToolTable(rawCarryTools, "CarryToolData")
local bruteCarryToolsByLevel, bruteCarryToolsById = BuildCarryToolTable(rawBruteCarryTools, "BruteCarryToolData")

-- 个人能力升级表索引
local runeRangeTiers: { RuneRangeConfig } = {}
local runeBatchTiers: { RuneBatchConfig } = {}
local sellBonusTiers: { SellBonusConfig } = {}
local personalAbilitiesById: { [number]: PersonalAbilityConfig } = {}
for index, row in rawAbilities do
	local context = "PersonalAbilityData[" .. tostring(index) .. "]"
	local id = AsPositiveInt(row, "id", context)
	assert(personalAbilitiesById[id] == nil, context .. ".id duplicate")
	local category = AsString(row, "category", context)
	local level = AsPositiveInt(row, "level", context)
	local cost = AsNumber(row, "cost", context)
	local runeRangeBonus = AsNumber(row, "runeRangeBonus", context)
	local runeBatch = AsNumber(row, "runeBatch", context)
	local sellBonus = AsNumber(row, "sellBonus", context)
	if category == "runeRange" then
		personalAbilitiesById[id] = table.freeze({
			id = id,
			category = "runeRange" :: "runeRange",
			level = level,
			cost = cost,
			runeRangeBonus = runeRangeBonus,
			runeBatch = runeBatch,
			sellBonus = sellBonus,
		})
		table.insert(runeRangeTiers, table.freeze({
			id = id,
			level = level,
			cost = cost,
			runeRangeBonus = runeRangeBonus,
		}))
	elseif category == "runeBatch" then
		personalAbilitiesById[id] = table.freeze({
			id = id,
			category = "runeBatch" :: "runeBatch",
			level = level,
			cost = cost,
			runeRangeBonus = runeRangeBonus,
			runeBatch = runeBatch,
			sellBonus = sellBonus,
		})
		table.insert(runeBatchTiers, table.freeze({
			id = id,
			level = level,
			cost = cost,
			runeBatch = runeBatch,
		}))
	elseif category == "sellBonus" then
		personalAbilitiesById[id] = table.freeze({
			id = id,
			category = "sellBonus" :: "sellBonus",
			level = level,
			cost = cost,
			runeRangeBonus = runeRangeBonus,
			runeBatch = runeBatch,
			sellBonus = sellBonus,
		})
		table.insert(sellBonusTiers, table.freeze({
			id = id,
			level = level,
			cost = cost,
			sellBonus = sellBonus,
		}))
	else
		error(context .. ".category unsupported: " .. category)
	end
end
table.freeze(personalAbilitiesById)

local function SortAndVerifyContiguous<T>(list: { T }, getLevel: (T) -> number, label: string): { T }
	assert(#list >= 1, label .. " must not be empty")
	table.sort(list, function(a: T, b: T): boolean
		return getLevel(a) < getLevel(b)
	end)
	for i, item in list do
		assert(getLevel(item) == i, label .. " levels must be contiguous from 1")
	end
	return table.freeze(list)
end

SortAndVerifyContiguous(runeRangeTiers, function(item: RuneRangeConfig): number return item.level end, "PersonalAbilityData.runeRange")
SortAndVerifyContiguous(runeBatchTiers, function(item: RuneBatchConfig): number return item.level end, "PersonalAbilityData.runeBatch")
SortAndVerifyContiguous(sellBonusTiers, function(item: SellBonusConfig): number return item.level end, "PersonalAbilityData.sellBonus")

-- 统一价格与最大等级索引
local costsByCategory: { [string]: { number } } = {}
do
	local rangeCosts: { number } = {}
	for i, item in runeRangeTiers do rangeCosts[i] = item.cost end
	costsByCategory.runeRange = table.freeze(rangeCosts)

	local runeCosts: { number } = {}
	for i, item in runeBatchTiers do runeCosts[i] = item.cost end
	costsByCategory.runeBatch = table.freeze(runeCosts)

	local sellCosts: { number } = {}
	for i, item in sellBonusTiers do sellCosts[i] = item.cost end
	costsByCategory.sellBonus = table.freeze(sellCosts)

	local weaponCosts: { number } = {}
	for i, item in weaponsByLevel do weaponCosts[i] = item.cost end
	costsByCategory.weapon = table.freeze(weaponCosts)

	local carryCosts: { number } = {}
	for i, item in carryToolsByLevel do carryCosts[i] = item.cost end
	costsByCategory.carryTool = table.freeze(carryCosts)
end
table.freeze(costsByCategory)

local bruteCostsByCategory: { [string]: { number } } = {}
do
	local weaponCosts: { number } = {}
	for i, item in bruteWeaponsByLevel do weaponCosts[i] = item.cost end
	bruteCostsByCategory.weapon = table.freeze(weaponCosts)

	local carryCosts: { number } = {}
	for i, item in bruteCarryToolsByLevel do carryCosts[i] = item.cost end
	bruteCostsByCategory.carryTool = table.freeze(carryCosts)
end
table.freeze(bruteCostsByCategory)

-- 自动化设施表索引
local facilitiesList: { AutomationFacilityConfig } = {}
local facilitiesById: { [number]: AutomationFacilityConfig } = {}
local facilityOrder: { number } = {}
for index, row in rawFacilities do
	local context = "AutomationFacilityData[" .. tostring(index) .. "]"
	local id = AsPositiveInt(row, "id", context)
	local rawPrereq = AsNonNegativeInt(row, "prerequisite", context)
	local item: AutomationFacilityConfig = {
		id = id,
		order = AsPositiveInt(row, "order", context),
		name_t = AsString(row, "name_t", context),
		desc_t = AsString(row, "desc_t", context),
		cost = AsNumber(row, "cost", context),
		prerequisite = if rawPrereq > 0 then rawPrereq else nil,
		padName = AsString(row, "padName", context),
	}
	assert(facilitiesById[item.id] == nil, context .. ".id duplicate")
	local frozen = table.freeze(item)
	table.insert(facilitiesList, frozen)
	facilitiesById[item.id] = frozen
end
table.sort(facilitiesList, function(a: AutomationFacilityConfig, b: AutomationFacilityConfig): boolean
	if a.order == b.order then
		return a.id < b.id
	end
	return a.order < b.order
end)
for _, item in facilitiesList do
	if item.prerequisite ~= nil then
		assert(item.prerequisite ~= item.id, "Self prerequisite on facility " .. tostring(item.id))
		assert(facilitiesById[item.prerequisite] ~= nil, "Unknown prerequisite " .. tostring(item.prerequisite) .. " on facility " .. tostring(item.id))
	end
	table.insert(facilityOrder, item.id)
end
table.freeze(facilitiesList)
table.freeze(facilitiesById)
table.freeze(facilityOrder)

local bulletPassivesList: { BulletPassiveConfig } = {}
local bulletPassivesByType: { [string]: { [number]: BulletPassiveConfig } } = {}
local bulletPassiveIds: { [number]: boolean } = {}
for index, row in rawBulletPassives do
	local context = "BulletPassiveData[" .. tostring(index) .. "]"
	local id = AsPositiveInt(row, "id", context)
	assert(bulletPassiveIds[id] == nil, context .. ".id duplicate")
	bulletPassiveIds[id] = true
	local passiveType = AsString(row, "passiveType", context)
	assert(passiveType ~= "", context .. ".passiveType must not be empty")
	local level = AsPositiveInt(row, "level", context)
	local item: BulletPassiveConfig = table.freeze({
		id = id,
		passiveType = passiveType,
		level = level,
		duration = AsNumber(row, "duration", context),
		effectDuration = AsNumber(row, "effectDuration", context),
		tickInterval = AsNumber(row, "tickInterval", context),
		damageRatio = AsNumber(row, "damageRatio", context),
		damageBonus = AsNumber(row, "damageBonus", context),
		slowFactor = AsNumber(row, "slowFactor", context),
		maxJumps = AsNonNegativeInt(row, "maxJumps", context),
		jumpRadius = AsNumber(row, "jumpRadius", context),
		hitRadiusBonus = AsNumber(row, "hitRadiusBonus", context),
		decayRate = AsNumber(row, "decayRate", context),
		minRatio = AsNumber(row, "minRatio", context),
		fireRateBonus = AsNumber(row, "fireRateBonus", context),
	})
	table.insert(bulletPassivesList, item)
	local byLevel = bulletPassivesByType[passiveType]
	if not byLevel then
		byLevel = {}
		bulletPassivesByType[passiveType] = byLevel
	end
	assert(byLevel[level] == nil, context .. " duplicate level for " .. passiveType)
	byLevel[level] = item
end
local REQUIRED_BULLET_PASSIVE_TYPES = { "Fire", "Freeze", "ChainLightning", "Pierce", "Overload", "IonCannon" }
for _, requiredType in REQUIRED_BULLET_PASSIVE_TYPES do
	local byLevel = bulletPassivesByType[requiredType]
	assert(byLevel ~= nil and byLevel[1] ~= nil, "BulletPassiveData missing required level-1 row for " .. requiredType)
end
table.freeze(bulletPassivesList)
for _, byLevel in bulletPassivesByType do
	table.freeze(byLevel)
end
table.freeze(bulletPassivesByType)

local function ParseHexColor(hexText: string, context: string): Color3
	local clean = if string.sub(hexText, 1, 1) == "#" then string.sub(hexText, 2) else hexText
	assert(#clean == 6, context .. ".crystalColor must be a 6-digit hex color")
	local r = tonumber(string.sub(clean, 1, 2), 16)
	local g = tonumber(string.sub(clean, 3, 4), 16)
	local b = tonumber(string.sub(clean, 5, 6), 16)
	assert(r ~= nil and g ~= nil and b ~= nil, context .. ".crystalColor invalid hex digits")
	return Color3.fromRGB(r :: number, g :: number, b :: number)
end

local whiteBodiesList: { WhiteBodyConfig } = {}
local whiteBodiesById: { [number]: WhiteBodyConfig } = {}
local whiteBodyTotalWeight = 0
for index, row in rawWhiteBodies do
	local context = "WhiteBodyData[" .. tostring(index) .. "]"
	local id = AsPositiveInt(row, "id", context)
	assert(whiteBodiesById[id] == nil, context .. ".id duplicate")
	local code = AsString(row, "code", context)
	local nameText = AsString(row, "name_t", context)
	local model = AsString(row, "model", context)
	local spawnWeight = AsNonNegativeInt(row, "spawnWeight", context)
	local maxHp = AsPositiveInt(row, "maxHp", context)
	local sellPrice = AsPositiveInt(row, "sellPrice", context)
	local crystalColorHex = AsString(row, "crystalColor", context)
	assert(code ~= "", context .. ".code must not be empty")
	assert(nameText ~= "", context .. ".name_t must not be empty")
	assert(model ~= "", context .. ".model must not be empty")
	local item: WhiteBodyConfig = table.freeze({
		id = id,
		code = code,
		name_t = nameText,
		model = model,
		spawnWeight = spawnWeight,
		maxHp = maxHp,
		sellPrice = sellPrice,
		crystalColorHex = crystalColorHex,
		crystalColor = ParseHexColor(crystalColorHex, context),
	})
	table.insert(whiteBodiesList, item)
	whiteBodiesById[id] = item
	whiteBodyTotalWeight += spawnWeight
end
table.sort(whiteBodiesList, function(a: WhiteBodyConfig, b: WhiteBodyConfig): boolean
	return a.id < b.id
end)
assert(#whiteBodiesList > 0 and whiteBodiesById[1] ~= nil, "WhiteBodyData must contain id=1 default row")
assert(whiteBodyTotalWeight > 0, "WhiteBodyData total spawnWeight must be > 0")
table.freeze(whiteBodiesList)
table.freeze(whiteBodiesById)

function GameData.GetPersonalUpgradeOrder(): { UpgradeCategory }
	return personalUpgradeOrder
end

function GameData.GetUpgradeCost(category: string, level: number): number?
	local costs = costsByCategory[category]
	if not costs or level < 1 or level % 1 ~= 0 then
		return nil
	end
	return costs[level]
end

function GameData.GetMaxUpgradeLevel(category: string): number
	local costs = costsByCategory[category]
	return if costs then #costs else 0
end

function GameData.GetWeaponByLevel(level: number): WeaponConfig
	return weaponsByLevel[level] or weaponsByLevel[1]
end

function GameData.GetWeaponById(id: number): WeaponConfig?
	return weaponsById[id]
end

function GameData.GetWeaponLevelByModel(modelName: string): number?
	return weaponLevelByModel[modelName]
end

function GameData.IsWeaponModel(modelName: string): boolean
	return knownWeaponModels[modelName] == true
end

function GameData.IsSameWeaponGroup(levelA: number, levelB: number): boolean
	local a = weaponsByLevel[levelA]
	local b = weaponsByLevel[levelB]
	return a ~= nil and b ~= nil and a.groupKey == b.groupKey
end

function GameData.IsSameCarryToolGroup(levelA: number, levelB: number): boolean
	local a = carryToolsByLevel[levelA]
	local b = carryToolsByLevel[levelB]
	return a ~= nil and b ~= nil and a.groupKey == b.groupKey
end

function GameData.IsSameBruteWeaponGroup(levelA: number, levelB: number): boolean
	local a = bruteWeaponsByLevel[levelA]
	local b = bruteWeaponsByLevel[levelB]
	return a ~= nil and b ~= nil and a.groupKey == b.groupKey
end

function GameData.IsSameBruteCarryToolGroup(levelA: number, levelB: number): boolean
	local a = bruteCarryToolsByLevel[levelA]
	local b = bruteCarryToolsByLevel[levelB]
	return a ~= nil and b ~= nil and a.groupKey == b.groupKey
end

function GameData.GetAllWeapons(): { WeaponConfig }
	return weaponsByLevel
end

function GameData.GetCarryToolByLevel(level: number): CarryToolConfig
	return carryToolsByLevel[level] or carryToolsByLevel[1]
end

function GameData.GetCarryToolById(id: number): CarryToolConfig?
	return carryToolsById[id]
end

function GameData.GetAllCarryTools(): { CarryToolConfig }
	return carryToolsByLevel
end

function GameData.GetBruteUpgradeOrder(): { BruteUpgradeCategory }
	return bruteUpgradeOrder
end

function GameData.GetBruteUpgradeCost(category: string, level: number): number?
	local costs = bruteCostsByCategory[category]
	if not costs or level < 1 or level % 1 ~= 0 then
		return nil
	end
	return costs[level]
end

function GameData.GetBruteMaxUpgradeLevel(category: string): number
	local costs = bruteCostsByCategory[category]
	return if costs then #costs else 0
end

function GameData.GetBruteWeaponByLevel(level: number): WeaponConfig
	return bruteWeaponsByLevel[level] or bruteWeaponsByLevel[1]
end

function GameData.GetBruteWeaponById(id: number): WeaponConfig?
	return bruteWeaponsById[id]
end

function GameData.GetAllBruteWeapons(): { WeaponConfig }
	return bruteWeaponsByLevel
end

function GameData.GetBruteCarryToolByLevel(level: number): CarryToolConfig
	return bruteCarryToolsByLevel[level] or bruteCarryToolsByLevel[1]
end

function GameData.GetBruteCarryToolById(id: number): CarryToolConfig?
	return bruteCarryToolsById[id]
end

function GameData.GetAllBruteCarryTools(): { CarryToolConfig }
	return bruteCarryToolsByLevel
end

function GameData.GetPersonalAbilityById(id: number): PersonalAbilityConfig?
	return personalAbilitiesById[id]
end

function GameData.GetRuneRangeTier(level: number): RuneRangeConfig
	return runeRangeTiers[level] or runeRangeTiers[1]
end

function GameData.GetRuneBatchTier(level: number): RuneBatchConfig
	return runeBatchTiers[level] or runeBatchTiers[1]
end

function GameData.GetSellBonusTier(level: number): SellBonusConfig
	return sellBonusTiers[level] or sellBonusTiers[1]
end

function GameData.GetFacility(facilityId: number): AutomationFacilityConfig?
	return facilitiesById[facilityId]
end

function GameData.GetFacilityOrder(): { number }
	return facilityOrder
end

function GameData.GetAllFacilities(): { AutomationFacilityConfig }
	return facilitiesList
end

function GameData.IsMeleeWeapon(tier: WeaponConfig): boolean
	return tier.weaponType == "Melee"
end

function GameData.IsProjectileWeapon(tier: WeaponConfig): boolean
	return tier.weaponType == "GrenadeLauncher" or tier.explosionRadius > 0
end

function GameData.IsHitscanWeapon(tier: WeaponConfig): boolean
	return not GameData.IsMeleeWeapon(tier) and not GameData.IsProjectileWeapon(tier)
end

function GameData.GetBulletPassive(passiveType: string, level: number): BulletPassiveConfig?
	local byLevel = bulletPassivesByType[passiveType]
	if not byLevel then
		return nil
	end
	local clamped = math.max(1, math.floor(level))
	local exact = byLevel[clamped]
	if exact then
		return exact
	end
	local bestLevel = 0
	local bestRow: BulletPassiveConfig? = nil
	for lv, row in byLevel do
		if lv <= clamped and lv > bestLevel then
			bestLevel = lv
			bestRow = row
		end
	end
	return bestRow
end

function GameData.GetAllBulletPassives(): { BulletPassiveConfig }
	return bulletPassivesList
end

function GameData.GetAllWhiteBodies(): { WhiteBodyConfig }
	return whiteBodiesList
end

function GameData.GetWhiteBodyById(id: number?): WhiteBodyConfig
	if typeof(id) == "number" then
		local found = whiteBodiesById[id]
		if found then
			return found
		end
	end
	return whiteBodiesById[1]
end

function GameData.RollWhiteBody(rng: Random): WhiteBodyConfig
	local pick = rng:NextNumber(0, whiteBodyTotalWeight)
	for _, entry in whiteBodiesList do
		if entry.spawnWeight > 0 then
			pick -= entry.spawnWeight
			if pick <= 0 then
				return entry
			end
		end
	end
	return whiteBodiesList[1]
end

function GameData.GetPotionSellPrice(quality: number?): number
	return GameData.GetWhiteBodyById(quality).sellPrice
end

function GameData.GetPotionCrystalColor(quality: number?): Color3
	return GameData.GetWhiteBodyById(quality).crystalColor
end

function GameData.GetPotionName(quality: number?): string
	return GameData.GetWhiteBodyById(quality).name_t
end

table.freeze(GameData)
return GameData
