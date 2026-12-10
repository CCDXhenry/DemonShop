-- 子弹被动词条纯规则：解析子弹视觉模型、穿透次数、射速伤害倍率与元素参数
--!strict
local GameData = require(script.Parent.GameData)

local BulletPassiveRules = {}

local function GetPassiveRow(passiveType: string, level: number): GameData.BulletPassiveConfig
	local row = GameData.GetBulletPassive(passiveType, level)
	assert(row ~= nil, "Missing BulletPassiveData row for " .. passiveType)
	return row
end

function BulletPassiveRules.ResolveBulletModel(tier: GameData.WeaponConfig): string
	if tier.bulletModel ~= "" then
		return tier.bulletModel
	end
	local ionLevel = tier.passiveIonCannon
	if ionLevel > 0 then
		return "IonCannon" .. tostring(math.clamp(math.floor(ionLevel), 1, 3))
	end
	local hasPierce = tier.passivePierce > 0
	if tier.passiveOverload > 0 then
		return if hasPierce then "BulletOverloadWithPiercement" else "BulletOverload"
	end
	if tier.passiveFire > 0 then
		if hasPierce then
			return "BulletFireWithPiercement"
		end
		return "BulletFire" .. tostring(math.clamp(math.floor(tier.passiveFire), 1, 3))
	end
	if tier.passiveLightning > 0 then
		if hasPierce then
			return "BulletLightningWithPiercement"
		end
		return "BulletLightning" .. tostring(math.clamp(math.floor(tier.passiveLightning), 1, 3))
	end
	if tier.passiveFreeze > 0 then
		return if hasPierce then "BulletIceWithPiercement" else "BulletIce"
	end
	if hasPierce then
		return "BulletPiercement"
	end
	return "Bullet1"
end

function BulletPassiveRules.GetPierceCount(tier: GameData.WeaponConfig): number
	if tier.passiveIonCannon > 0 then
		return -1
	end
	return math.max(0, math.floor(tier.passivePierce))
end

function BulletPassiveRules.GetEffectiveFireInterval(tier: GameData.WeaponConfig): number
	if tier.passiveOverload > 0 then
		local row = GetPassiveRow("Overload", tier.passiveOverload)
		return tier.fireInterval / (1 + math.max(0, row.fireRateBonus))
	end
	return tier.fireInterval
end

function BulletPassiveRules.GetBulletHitDamage(tier: GameData.WeaponConfig, scatterIndex: number, pierceHitIndex: number): number
	local base = tier.damage
	if scatterIndex > 0 and tier.extraDamageRatio > 0 then
		base *= tier.extraDamageRatio
	end
	if tier.passiveOverload > 0 then
		local overloadRow = GetPassiveRow("Overload", tier.passiveOverload)
		base *= (1 + math.max(0, overloadRow.damageBonus))
	end
	if tier.passiveIonCannon > 0 then
		local ionRow = GetPassiveRow("IonCannon", tier.passiveIonCannon)
		base *= ionRow.damageRatio
	elseif pierceHitIndex > 0 then
		local pierceRow = GetPassiveRow("Pierce", 1)
		local ratio = math.max(pierceRow.minRatio, 1 - pierceHitIndex * pierceRow.decayRate)
		base *= ratio
	end
	return math.max(1, math.round(base))
end

function BulletPassiveRules.GetFireBurnParams(tier: GameData.WeaponConfig): (number?, number?, number?)
	if tier.passiveFire <= 0 then
		return nil, nil, nil
	end
	local row = GetPassiveRow("Fire", tier.passiveFire)
	local dmgPerTick = math.max(1, math.round(tier.damage * row.damageRatio))
	return dmgPerTick, row.tickInterval, row.duration
end

function BulletPassiveRules.GetFreezeParams(tier: GameData.WeaponConfig): (number?, number?)
	if tier.passiveFreeze <= 0 then
		return nil, nil
	end
	local row = GetPassiveRow("Freeze", tier.passiveFreeze)
	return row.duration, row.slowFactor
end

function BulletPassiveRules.GetChainLightningParams(tier: GameData.WeaponConfig): (number?, number?, number?, number?, number?)
	if tier.passiveLightning <= 0 then
		return nil, nil, nil, nil, nil
	end
	local row = GetPassiveRow("ChainLightning", tier.passiveLightning)
	local baseDamage = math.max(1, math.round(tier.damage * row.damageRatio))
	return row.maxJumps, baseDamage, row.jumpRadius, row.decayRate, row.minRatio
end

function BulletPassiveRules.GetBulletRadiusBonus(tier: GameData.WeaponConfig): number
	if tier.passiveIonCannon > 0 then
		local row = GetPassiveRow("IonCannon", tier.passiveIonCannon)
		return row.hitRadiusBonus
	end
	return 0
end

function BulletPassiveRules.GetOverloadEffectDuration(): number
	return GetPassiveRow("Overload", 1).effectDuration
end

function BulletPassiveRules.GetChainBeamDuration(): number
	return GetPassiveRow("ChainLightning", 1).effectDuration
end

function BulletPassiveRules.GetDefaultFreezeSlowFactor(): number
	return GetPassiveRow("Freeze", 1).slowFactor
end

return BulletPassiveRules
