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

return Rules
