-- 玩家存档纯规则：校验初始版本的完整原生资料并生成独立保存快照
--!strict
local Config = require(script.Parent.GameConfig)
export type Settings = Config.SettingInfo
-- 原生 PlayerSaveInfo 同时用于运行时快照和持久化，不维护第二套字段。
export type Profile = Config.PlayerSaveInfo
local Rules = {}
local function Finite(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function Integer(value: unknown): boolean
	return Finite(value) and (value :: number) >= 0 and (value :: number) % 1 == 0 and (value :: number) <= Config.Player.Economy.MaximumCoins
end
function Rules.New(now: number?): Profile
	return Config.CreateDefaultPlayerSaveInfo(now)
end
local function StringListValid(value: unknown, maxLen: number): boolean
	if type(value) ~= "table" then
		return false
	end
	local list = value :: { [unknown]: unknown }
	local seen: { [string]: boolean } = {}
	local count = 0
	for index, entry in list do
		if
			not Integer(index)
			or (index :: number) < 1
			or (index :: number) > #list
			or type(entry) ~= "string"
			or #entry == 0
			or #entry > maxLen
			or seen[entry]
		then
			return false
		end
		seen[entry] = true
		count += 1
	end
	return count == #list
end

local function PositiveIntListValid(value: unknown, maxCount: number): boolean
	if type(value) ~= "table" then
		return false
	end
	local list = value :: { [unknown]: unknown }
	local seen: { [number]: boolean } = {}
	local count = 0
	for index, entry in list do
		if
			not Integer(index)
			or (index :: number) < 1
			or (index :: number) > #list
			or not Integer(entry)
			or (entry :: number) < 1
			or seen[entry :: number]
		then
			return false
		end
		seen[entry :: number] = true
		count += 1
	end
	return count == #list and count <= maxCount
end

local function PermanentDataValid(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local perm = value :: { [string]: unknown }
	if
		not PositiveIntListValid(perm.ownedItemIds, 64)
		or not PositiveIntListValid(perm.giftedItemIds, 64)
		or not Integer(perm.reviveTalismanStock)
		or not StringListValid(perm.unlockedBrushSkins, 32)
		or not StringListValid(perm.unlockedCartSkins, 32)
		or type(perm.dailyVipCannonLastClaimedUtc) ~= "string"
		or #perm.dailyVipCannonLastClaimedUtc > 32
		or not StringListValid(perm.processedReceiptIds, 128)
	then
		return false
	end
	if type(perm.loadoutSettings) ~= "table" then
		return false
	end
	local loadout = perm.loadoutSettings :: { [string]: unknown }
	if type(loadout.equippedBrushSkin) ~= "string" or #loadout.equippedBrushSkin > 32 or type(loadout.equippedCartSkin) ~= "string" or #loadout.equippedCartSkin > 32 then
		return false
	end
	for _, flagKey in { "showGoldPouchModel", "showStarterWalletModel", "showMagnetBeltModel", "showNightGogglesModel", "showVipCrownModel" } do
		if type(loadout[flagKey]) ~= "boolean" then
			return false
		end
	end
	return true
end

function Rules.CopyPermanentData(perm: Config.PermanentSaveData?): Config.PermanentSaveData
	if not perm then
		return Config.CreateDefaultPermanentData()
	end
	return {
		ownedItemIds = table.clone(perm.ownedItemIds),
		giftedItemIds = table.clone(perm.giftedItemIds),
		reviveTalismanStock = perm.reviveTalismanStock,
		unlockedBrushSkins = table.clone(perm.unlockedBrushSkins),
		unlockedCartSkins = table.clone(perm.unlockedCartSkins),
		loadoutSettings = table.clone(perm.loadoutSettings),
		dailyVipCannonLastClaimedUtc = perm.dailyVipCannonLastClaimedUtc,
		processedReceiptIds = table.clone(perm.processedReceiptIds),
	}
end

local function StringListEqual(a: { string }, b: { string }): boolean
	if #a ~= #b then
		return false
	end
	for i, item in a do
		if b[i] ~= item then
			return false
		end
	end
	return true
end

local function NumberListEqual(a: { number }, b: { number }): boolean
	if #a ~= #b then
		return false
	end
	for i, item in a do
		if b[i] ~= item then
			return false
		end
	end
	return true
end

local function PermanentDataEqual(aRaw: Config.PermanentSaveData?, bRaw: Config.PermanentSaveData?): boolean
	local a = aRaw or Config.CreateDefaultPermanentData()
	local b = bRaw or Config.CreateDefaultPermanentData()
	if
		a.reviveTalismanStock ~= b.reviveTalismanStock
		or a.dailyVipCannonLastClaimedUtc ~= b.dailyVipCannonLastClaimedUtc
		or not NumberListEqual(a.ownedItemIds, b.ownedItemIds)
		or not NumberListEqual(a.giftedItemIds, b.giftedItemIds)
		or not StringListEqual(a.unlockedBrushSkins, b.unlockedBrushSkins)
		or not StringListEqual(a.unlockedCartSkins, b.unlockedCartSkins)
		or not StringListEqual(a.processedReceiptIds, b.processedReceiptIds)
	then
		return false
	end
	local la, lb = a.loadoutSettings, b.loadoutSettings
	return la.equippedBrushSkin == lb.equippedBrushSkin
		and la.equippedCartSkin == lb.equippedCartSkin
		and la.showGoldPouchModel == lb.showGoldPouchModel
		and la.showStarterWalletModel == lb.showStarterWalletModel
		and la.showMagnetBeltModel == lb.showMagnetBeltModel
		and la.showNightGogglesModel == lb.showNightGogglesModel
		and la.showVipCrownModel == lb.showVipCrownModel
end

local function JsonSafe(value: unknown, depth: number): boolean
	if depth > 12 then
		return false
	end
	local valueType = type(value)
	if valueType == "string" or valueType == "boolean" then
		return true
	elseif valueType == "number" then
		return Finite(value)
	elseif valueType ~= "table" then
		return false
	end
	local tbl = value :: { [unknown]: unknown }
	local stringCount = 0
	local numberCount = 0
	local maxInt = 0
	for k, v in tbl do
		local kType = type(k)
		if kType == "string" then
			stringCount += 1
		elseif kType == "number" then
			local num = k :: number
			if not Finite(num) or num < 1 or num % 1 ~= 0 then
				return false
			end
			numberCount += 1
			if num > maxInt then
				maxInt = num
			end
		else
			return false
		end
		if stringCount > 0 and numberCount > 0 then
			return false
		end
		if not JsonSafe(v, depth + 1) then
			return false
		end
	end
	if numberCount > 0 and maxInt ~= numberCount then
		return false
	end
	return true
end

function Rules.IsJsonSafe(value: unknown): boolean
	return JsonSafe(value, 0)
end

function Rules.Validate(value: unknown): (boolean, string?)
	if type(value) ~= "table" then
		return false, "invalidProfile"
	end
	local p = value :: { [string]: unknown }
	if p.dataVersion ~= Config.PlayerSaveInfoDataVersion or p.version ~= nil then
		return false, "invalidVersion"
	end
	if not Integer(p.coins) then
		return false, "invalidCoins"
	end
	if
		not Integer(p.firstEnterTime)
		or type(p.firstEnterVersion) ~= "string"
		or #p.firstEnterVersion > 64
		or not Finite(p.gameTime)
		or (p.gameTime :: number) < 0
		or (p.gameTime :: number) > Config.Player.Economy.MaximumCoins
		or not Integer(p.loginDays)
		or not Integer(p.lastOnlineDateUTC)
	then
		return false, "invalidStatistics"
	end
	if type(p.settingInfo) ~= "table" then
		return false, "invalidSettings"
	end
	local settings = p.settingInfo :: { [string]: unknown }
	for _, key in { "bgmVolume", "soundEffectVolume" } do
		local v = settings[key]
		if not Finite(v) or (v :: number) < 0 or (v :: number) > 1 then
			return false, "invalidSettings"
		end
	end
	if type(settings.vibrationOn) ~= "boolean" then
		return false, "invalidSettings"
	end
	if type(p.ownedGamePassList) ~= "table" then
		return false, "invalidPasses"
	end
	local passes = p.ownedGamePassList :: { [unknown]: unknown }
	local seen: { [number]: boolean } = {}
	local count = 0
	for index, id in passes do
		if not Integer(index) or (index :: number) < 1 or (index :: number) > #passes or not Integer(id) or (id :: number) < 1 or seen[id :: number] then
			return false, "invalidPasses"
		end
		seen[id :: number] = true
		count += 1
	end
	if count ~= #passes then
		return false, "invalidPasses"
	end
	-- 允许升级前的老测试存档缺少 permanentData，由 Copy 自动补齐默认值
	if p.permanentData ~= nil and not PermanentDataValid(p.permanentData) then
		return false, "invalidPermanentData"
	end
	if p.manualTutorialCompleted ~= nil and type(p.manualTutorialCompleted) ~= "boolean" then
		return false, "invalidTutorial"
	end
	if not JsonSafe(value, 0) then
		return false, "invalidJsonStructure"
	end
	return true, nil
end
function Rules.Copy(profile: Profile): Profile
	local result = table.clone(profile)
	result.settingInfo = table.clone(profile.settingInfo)
	result.ownedGamePassList = table.clone(profile.ownedGamePassList)
	result.permanentData = Rules.CopyPermanentData(profile.permanentData)
	result.manualTutorialCompleted = profile.manualTutorialCompleted == true
	return result
end
function Rules.Equal(a: Profile, b: Profile): boolean
	for _, key in { "dataVersion", "coins", "firstEnterTime", "firstEnterVersion", "gameTime", "loginDays", "lastOnlineDateUTC" } do
		local left = (a :: unknown) :: { [string]: unknown }
		local right = (b :: unknown) :: { [string]: unknown }
		if left[key] ~= right[key] then
			return false
		end
	end
	if
		a.settingInfo.bgmVolume ~= b.settingInfo.bgmVolume
		or a.settingInfo.soundEffectVolume ~= b.settingInfo.soundEffectVolume
		or a.settingInfo.vibrationOn ~= b.settingInfo.vibrationOn
		or #a.ownedGamePassList ~= #b.ownedGamePassList
	then
		return false
	end
	for i, id in a.ownedGamePassList do
		if b.ownedGamePassList[i] ~= id then
			return false
		end
	end
	if (a.manualTutorialCompleted == true) ~= (b.manualTutorialCompleted == true) then
		return false
	end
	return PermanentDataEqual(a.permanentData, b.permanentData)
end
return Rules
