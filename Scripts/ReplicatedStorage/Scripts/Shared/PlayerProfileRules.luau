-- 玩家资料纯规则：UTC 登录、在线时长、设置和通行证变更
--!strict
local Config = require(script.Parent.GameConfig)
export type MutableProfile = {
	loginDays: number,
	lastOnlineDateUTC: number,
	gameTime: number,
	settingInfo: Config.SettingInfo,
	ownedGamePassList: { number },
}
local Rules = {}
function Rules.Login(profile: MutableProfile, now: number): ()
	local day = math.floor(now / 86400) * 86400
	if profile.loginDays == 0 or day > profile.lastOnlineDateUTC then
		profile.loginDays += 1
		profile.lastOnlineDateUTC = day
	end
end
function Rules.AddTime(profile: MutableProfile, seconds: number): boolean
	if seconds ~= seconds or seconds <= 0 or seconds == math.huge then
		return false
	end
	profile.gameTime = math.min(Config.Player.Economy.MaximumCoins, profile.gameTime + seconds)
	return true
end
function Rules.Setting(profile: MutableProfile, key: string, value: unknown): boolean
	if key == "vibrationOn" then
		if type(value) ~= "boolean" or profile.settingInfo.vibrationOn == value then
			return false
		end
		profile.settingInfo.vibrationOn = value
	elseif key == "bgmVolume" or key == "soundEffectVolume" then
		if type(value) ~= "number" or value ~= value or value < 0 or value > 1 then
			return false
		end
		if key == "bgmVolume" then
			if profile.settingInfo.bgmVolume == value then
				return false
			end
			profile.settingInfo.bgmVolume = value
		else
			if profile.settingInfo.soundEffectVolume == value then
				return false
			end
			profile.settingInfo.soundEffectVolume = value
		end
	else
		return false
	end
	return true
end
function Rules.GrantPass(profile: MutableProfile, id: number): boolean
	if id ~= id or id <= 0 or id % 1 ~= 0 or id > Config.Player.Economy.MaximumCoins or table.find(profile.ownedGamePassList, id) then
		return false
	end
	table.insert(profile.ownedGamePassList, id)
	return true
end

function Rules.GetItemIdByProductId(productId: number): number?
	if productId <= 0 then
		return nil
	end
	for itemId, cfg in Config.PermanentItems do
		if cfg.productId == productId then
			return itemId
		end
	end
	return nil
end

function Rules.GetItemIdByGiftProductId(productId: number): number?
	if productId <= 0 then
		return nil
	end
	for itemId, cfg in Config.PermanentItems do
		if cfg.giftProductId > 0 and cfg.giftProductId == productId then
			return itemId
		end
	end
	return nil
end

function Rules.ResolveProductPurchase(productId: number): (number?, ("Purchase" | "Gift")?)
	local selfItemId = Rules.GetItemIdByProductId(productId)
	if selfItemId then
		return selfItemId, "Purchase"
	end
	local giftItemId = Rules.GetItemIdByGiftProductId(productId)
	if giftItemId then
		return giftItemId, "Gift"
	end
	return nil, nil
end

function Rules.HasPermanentItem(perm: Config.PermanentSaveData?, itemId: number): boolean
	if not perm then
		return false
	end
	return table.find(perm.ownedItemIds, itemId) ~= nil or table.find(perm.giftedItemIds, itemId) ~= nil
end

function Rules.GrantPermanentItem(perm: Config.PermanentSaveData, itemId: number, source: "Purchase" | "Gift" | "Debug"): boolean
	local cfg = Config.PermanentItems[itemId]
	if not cfg then
		return false
	end
	local alreadyOwned = Rules.HasPermanentItem(perm, itemId)
	local targetList = if source == "Gift" then perm.giftedItemIds else perm.ownedItemIds
	local listChanged = false
	if not table.find(targetList, itemId) then
		table.insert(targetList, itemId)
		listChanged = true
	end
	if not alreadyOwned then
		if cfg.grantTalismanCount > 0 then
			perm.reviveTalismanStock += cfg.grantTalismanCount
		end
		if cfg.unlockBrushSkinId then
			if not table.find(perm.unlockedBrushSkins, cfg.unlockBrushSkinId) then
				table.insert(perm.unlockedBrushSkins, cfg.unlockBrushSkinId)
			end
			if perm.loadoutSettings.equippedBrushSkin == "Default" or cfg.unlockBrushSkinId == "MasterAbyss" then
				perm.loadoutSettings.equippedBrushSkin = cfg.unlockBrushSkinId
			end
		end
	elseif cfg.unlockBrushSkinId and not table.find(perm.unlockedBrushSkins, cfg.unlockBrushSkinId) then
		table.insert(perm.unlockedBrushSkins, cfg.unlockBrushSkinId)
	end
	return (not alreadyOwned) or listChanged
end

function Rules.RevokePermanentItem(perm: Config.PermanentSaveData, itemId: number): boolean
	local changed = false
	for _, list in { perm.ownedItemIds, perm.giftedItemIds } do
		local idx = table.find(list, itemId)
		if idx then
			table.remove(list, idx)
			changed = true
		end
	end
	local cfg = Config.PermanentItems[itemId]
	if cfg and cfg.unlockBrushSkinId then
		local skinIdx = table.find(perm.unlockedBrushSkins, cfg.unlockBrushSkinId)
		if skinIdx then
			table.remove(perm.unlockedBrushSkins, skinIdx)
			changed = true
		end
		if perm.loadoutSettings.equippedBrushSkin == cfg.unlockBrushSkinId then
			perm.loadoutSettings.equippedBrushSkin = "Default"
		end
	end
	return changed
end

function Rules.ConsumeReviveTalisman(perm: Config.PermanentSaveData): boolean
	if perm.reviveTalismanStock <= 0 then
		return false
	end
	perm.reviveTalismanStock -= 1
	return true
end

function Rules.UpdatePermanentLoadout(perm: Config.PermanentSaveData, key: string, value: unknown): boolean
	local loadout = perm.loadoutSettings
	if key == "equippedBrushSkin" then
		if type(value) ~= "string" or not Config.PermanentBrushSkins[value] or not table.find(perm.unlockedBrushSkins, value) then
			return false
		end
		if loadout.equippedBrushSkin == value then
			return false
		end
		loadout.equippedBrushSkin = value
		return true
	end
	if
		key == "showGoldPouchModel"
		or key == "showStarterWalletModel"
		or key == "showMagnetBeltModel"
		or key == "showNightGogglesModel"
		or key == "showVipCrownModel"
	then
		if type(value) ~= "boolean" then
			return false
		end
		local mutable = (loadout :: unknown) :: { [string]: unknown }
		if mutable[key] == value then
			return false
		end
		mutable[key] = value
		return true
	end
	return false
end

function Rules.HasProcessedReceipt(perm: Config.PermanentSaveData?, receiptId: string): boolean
	return perm ~= nil and table.find(perm.processedReceiptIds, receiptId) ~= nil
end

function Rules.RecordProcessedReceipt(perm: Config.PermanentSaveData, receiptId: string): boolean
	if receiptId == "" or #receiptId > 128 or table.find(perm.processedReceiptIds, receiptId) ~= nil then
		return false
	end
	table.insert(perm.processedReceiptIds, receiptId)
	local limit = Config.PermanentTuning.MaxProcessedReceipts
	while #perm.processedReceiptIds > limit do
		table.remove(perm.processedReceiptIds, 1)
	end
	return true
end

local function PushBoundedUniqueId(list: { string }, id: string, limit: number): ()
	if not table.find(list, id) then
		table.insert(list, id)
	end
	while #list > limit do
		table.remove(list, 1)
	end
end

function Rules.GetPermanentUpgradeLevel(data: Config.DiamondSaveData?, key: Config.PermanentUpgradeKey): number
	if not data or not data.upgrades then
		return 0
	end
	local raw = ((data.upgrades :: unknown) :: { [string]: unknown })[key :: string]
	if type(raw) ~= "number" or raw ~= raw or raw < 0 or raw % 1 ~= 0 then
		return 0
	end
	local cfg = Config.PermanentUpgrades[key]
	local maxLevel = if cfg then cfg.maxLevel else 5
	return math.clamp(raw, 0, maxLevel)
end

function Rules.GetPermanentUpgradeEffect(key: Config.PermanentUpgradeKey, level: number): number
	local cfg = Config.PermanentUpgrades[key]
	if not cfg or level <= 0 then
		return 0
	end
	local clamped = math.clamp(math.floor(level), 0, cfg.maxLevel)
	if clamped <= 0 then
		return 0
	end
	local tier = cfg.tiers[clamped]
	return if tier then tier.effectValue else 0
end

function Rules.GetPermanentUpgradeNextCost(key: Config.PermanentUpgradeKey, currentLevel: number): number?
	local cfg = Config.PermanentUpgrades[key]
	if not cfg then
		return nil
	end
	local nextLevel = math.floor(currentLevel) + 1
	if nextLevel < 1 or nextLevel > cfg.maxLevel then
		return nil
	end
	local tier = cfg.tiers[nextLevel]
	return if tier then tier.costDiamonds else nil
end

function Rules.HasAffordableUpgrade(data: Config.DiamondSaveData?): boolean
	if not data then
		return false
	end
	for _, key in Config.PermanentUpgradeOrder do
		local lv = Rules.GetPermanentUpgradeLevel(data, key)
		local cost = Rules.GetPermanentUpgradeNextCost(key, lv)
		if cost ~= nil and data.diamonds >= cost then
			return true
		end
	end
	return false
end

function Rules.HasAnyPermanentUpgrade(data: Config.DiamondSaveData?): boolean
	if not data then
		return false
	end
	for _, key in Config.PermanentUpgradeOrder do
		if Rules.GetPermanentUpgradeLevel(data, key) > 0 then
			return true
		end
	end
	return false
end

function Rules.ComputeSettlementDiamondReward(
	survivedNights: number,
	isNormalSettlement: boolean,
	firstSettlementClaimed: boolean
): (number, boolean)
	local clampedNights = math.clamp(math.floor(survivedNights), 0, Config.DiamondTuning.MaxSettlementNights)
	if not isNormalSettlement and clampedNights <= 0 then
		return 0, false
	end
	local tier = Config.SettlementDiamondRewards[clampedNights]
	if not tier then
		return 0, false
	end
	local eligibleForFirstFloor = (isNormalSettlement or clampedNights >= 1) and not firstSettlementClaimed
	if eligibleForFirstFloor then
		return math.max(tier.normalDiamonds, tier.firstSettlementFloor), true
	end
	return tier.normalDiamonds, false
end

function Rules.ApplySettlementDiamondReward(
	data: Config.DiamondSaveData,
	roundId: string,
	amount: number,
	consumeFirstClaim: boolean
): boolean
	if roundId == "" or #roundId > 64 then
		return false
	end
	if amount < 0 or amount ~= amount or amount % 1 ~= 0 then
		return false
	end
	if table.find(data.settledRoundIds, roundId) ~= nil then
		return false
	end
	data.diamonds = math.min(Config.DiamondTuning.MaxDiamonds, data.diamonds + amount)
	if consumeFirstClaim then
		data.firstSettlementClaimed = true
	end
	PushBoundedUniqueId(data.settledRoundIds, roundId, Config.DiamondTuning.MaxSettledRoundIds)
	return true
end

function Rules.ApplySettlementDiamondDelta(
	data: Config.DiamondSaveData,
	roundId: string,
	deltaAmount: number,
	consumeFirstClaim: boolean
): boolean
	if roundId == "" or #roundId > 64 then
		return false
	end
	if deltaAmount < 0 or deltaAmount ~= deltaAmount or deltaAmount % 1 ~= 0 then
		return false
	end
	local needConsume = consumeFirstClaim and not data.firstSettlementClaimed
	if deltaAmount == 0 and not needConsume then
		return false
	end
	if table.find(data.settledRoundIds, roundId) == nil then
		return false
	end
	data.diamonds = math.min(Config.DiamondTuning.MaxDiamonds, data.diamonds + deltaAmount)
	if needConsume then
		data.firstSettlementClaimed = true
	end
	return true
end

function Rules.QueuePendingDiamondReward(
	data: Config.DiamondSaveData,
	roundId: string,
	amount: number,
	consumeFirstClaim: boolean
): boolean
	if roundId == "" or #roundId > 64 or amount < 0 or amount ~= amount or amount % 1 ~= 0 then
		return false
	end
	if table.find(data.settledRoundIds, roundId) ~= nil then
		return false
	end
	local queue = data.pendingRewards
	if not queue then
		queue = {}
		data.pendingRewards = queue
	end
	for _, entry in queue :: { Config.PendingDiamondReward } do
		if entry.roundId == roundId then
			return false
		end
	end
	table.insert(queue :: { Config.PendingDiamondReward }, {
		roundId = roundId,
		amount = amount,
		consumeFirstClaim = consumeFirstClaim == true,
	})
	while #(queue :: { Config.PendingDiamondReward }) > Config.DiamondTuning.MaxPendingRewards do
		table.remove(queue :: { Config.PendingDiamondReward }, 1)
	end
	return true
end

function Rules.FlushPendingDiamondRewards(data: Config.DiamondSaveData): number
	local queue = data.pendingRewards
	if not queue or #queue == 0 then
		return 0
	end
	local grantedTotal = 0
	for _, entry in queue do
		local amount = entry.amount
		local consume = entry.consumeFirstClaim
		if consume and data.firstSettlementClaimed then
			-- 若在此期间首次结算资格已先被其它路径消耗，仍按待补发记录本身金额核销，不再重复触发首次标记
			consume = false
		end
		if Rules.ApplySettlementDiamondReward(data, entry.roundId, amount, consume) then
			grantedTotal += amount
		end
	end
	table.clear(queue)
	return grantedTotal
end

function Rules.CanPurchasePermanentUpgrade(
	data: Config.DiamondSaveData,
	key: Config.PermanentUpgradeKey,
	expectedLevel: number
): (boolean, string?, number?)
	local cfg = Config.PermanentUpgrades[key]
	if not cfg then
		return false, "InvalidKey", nil
	end
	local currentLevel = Rules.GetPermanentUpgradeLevel(data, key)
	if expectedLevel ~= currentLevel then
		return false, "LevelMismatch", nil
	end
	if currentLevel >= cfg.maxLevel then
		return false, "MaxLevel", nil
	end
	local cost = Rules.GetPermanentUpgradeNextCost(key, currentLevel)
	if cost == nil then
		return false, "MaxLevel", nil
	end
	if data.diamonds < cost then
		return false, "InsufficientDiamonds", cost - data.diamonds
	end
	return true, nil, 0
end

function Rules.ApplyPermanentUpgradePurchase(
	data: Config.DiamondSaveData,
	key: Config.PermanentUpgradeKey,
	expectedLevel: number,
	requestId: string
): (boolean, string?, number?)
	if requestId == "" or #requestId > 64 then
		return false, "InvalidRequest", nil
	end
	if table.find(data.processedUpgradeRequestIds, requestId) ~= nil then
		return true, "DuplicateRequest", 0
	end
	local canBuy, errCode, shortage = Rules.CanPurchasePermanentUpgrade(data, key, expectedLevel)
	if not canBuy then
		return false, errCode, shortage
	end
	local currentLevel = Rules.GetPermanentUpgradeLevel(data, key)
	local cost = Rules.GetPermanentUpgradeNextCost(key, currentLevel) :: number
	data.diamonds -= cost
	local upgrades = (data.upgrades :: unknown) :: { [string]: number }
	upgrades[key] = currentLevel + 1
	PushBoundedUniqueId(data.processedUpgradeRequestIds, requestId, Config.DiamondTuning.MaxProcessedUpgradeRequestIds)
	return true, nil, 0
end

local function ResolveBrushSkinId(brushSkinOrMaster: unknown): string
	if typeof(brushSkinOrMaster) == "string" and Config.PermanentBrushSkins[brushSkinOrMaster] ~= nil then
		return brushSkinOrMaster
	end
	if brushSkinOrMaster == true then
		return "MasterAbyss"
	end
	return "Default"
end

function Rules.GetBrushSkinConfig(brushSkinOrMaster: unknown): Config.PermanentBrushSkinConfig
	local skinId = ResolveBrushSkinId(brushSkinOrMaster)
	return Config.PermanentBrushSkins[skinId] or Config.PermanentBrushSkins.Default
end

function Rules.ComputePaintRadius(brushSkinOrMaster: unknown, rangeMultiplier: number?): number
	local cfg = Rules.GetBrushSkinConfig(brushSkinOrMaster)
	local mult = if typeof(rangeMultiplier) == "number" and rangeMultiplier > 0 then rangeMultiplier else 1
	return math.max(0.01, Config.Paint.Brush.Radius * cfg.paintRadiusScale * mult)
end

function Rules.ComputePaintSpeedMultiplier(brushSkinOrMaster: unknown, brushSpeedLevel: number): number
	local cfg = Rules.GetBrushSkinConfig(brushSkinOrMaster)
	local baseScale = math.max(0.05, cfg.paintSpeedScale)
	local upgradeBonus = Rules.GetPermanentUpgradeEffect(Config.PermanentUpgradeKey.BrushSpeed, brushSpeedLevel)
	return baseScale * (1 + upgradeBonus)
end

function Rules.ComputeWallRitualRadiusScale(brushSkinOrMaster: unknown, rangeMultiplier: number?): number
	local cfg = Rules.GetBrushSkinConfig(brushSkinOrMaster)
	local mult = if typeof(rangeMultiplier) == "number" and rangeMultiplier > 0 then rangeMultiplier else 1
	return math.max(0.05, cfg.ritualRadiusScale * mult)
end

function Rules.ComputeWallRitualSpeedMultiplier(brushSkinOrMaster: unknown, brushSpeedLevel: number): number
	local cfg = Rules.GetBrushSkinConfig(brushSkinOrMaster)
	local baseScale = math.max(0.05, cfg.ritualSpeedScale)
	local upgradeBonus = Rules.GetPermanentUpgradeEffect(Config.PermanentUpgradeKey.BrushSpeed, brushSpeedLevel)
	return baseScale * (1 + upgradeBonus)
end

function Rules.GetBrushBatchBonus(brushSkinOrMaster: unknown): number
	local cfg = Rules.GetBrushSkinConfig(brushSkinOrMaster)
	return math.max(0, math.floor(cfg.batchBonus))
end

function Rules.ApplyBonusAttackDamage(baseDamage: number, bonusDamageLevel: number): number
	if baseDamage <= 0 or bonusDamageLevel <= 0 then
		return baseDamage
	end
	local bonusRatio = Rules.GetPermanentUpgradeEffect(Config.PermanentUpgradeKey.BonusDamage, bonusDamageLevel)
	if bonusRatio <= 0 then
		return baseDamage
	end
	return math.round(baseDamage * (1 + bonusRatio))
end

return Rules
