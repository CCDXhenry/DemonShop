-- 子弹被动词条纯规则：解析子弹视觉模型、穿透次数、射速伤害倍率与元素参数
--!strict
local Config = require(script.Parent.GameConfig)
local GameData = require(script.Parent.GameData)

local BulletPassiveRules = {}

local DefaultPassive = table.freeze({
	Fire = table.freeze({
		Duration = 4.0,
		TickInterval = 0.5,
		DamageRatioByLevel = table.freeze({ [1] = 0.2, [2] = 0.3, [3] = 0.45 }),
	}),
	Freeze = table.freeze({
		Duration = 2.5,
		SlowFactor = 0.35,
	}),
	ChainLightning = table.freeze({
		MaxJumpsByLevel = table.freeze({ [1] = 3, [2] = 4, [3] = 5 }),
		JumpRadius = 18,
		DamageRatioByLevel = table.freeze({ [1] = 0.55, [2] = 0.7, [3] = 0.85 }),
		DecayPerJump = 0.15,
		BeamDuration = 0.2,
	}),
	Pierce = table.freeze({
		DamageDecayPerHit = 0.1,
		MinDamageRatio = 0.4,
	}),
	Overload = table.freeze({
		FireRateBonus = 0.35,
		DamageBonus = 0.2,
		EffectDuration = 1.2,
	}),
	IonCannon = table.freeze({
		DamageMultiplierByLevel = table.freeze({ [1] = 1.15, [2] = 1.25, [3] = 1.4 }),
		HitRadiusBonus = 0.8,
	}),
})

local function GetPassiveConfig(): typeof(DefaultPassive)
	local gun = (Config.Combat :: any).Gun
	local passive = if gun then gun.Passive else nil
	return if typeof(passive) == "table" then passive else DefaultPassive
end

local function GetLevelValue(map: { [number]: number }, level: number, fallback: number): number
	local clamped = math.max(1, math.floor(level))
	local exact = map[clamped]
	if exact ~= nil then
		return exact
	end
	local bestKey = 0
	local bestVal = fallback
	for k, v in map do
		if k <= clamped and k > bestKey then
			bestKey = k
			bestVal = v
		end
	end
	return bestVal
end

local function GetPassiveRow(passiveType: string, level: number): GameData.BulletPassiveConfig?
	local getter = (GameData :: any).GetBulletPassive
	if typeof(getter) == "function" then
		return getter(passiveType, level)
	end
	return nil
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
		local bonus = if row then row.fireRateBonus else (GetPassiveConfig().Overload or DefaultPassive.Overload).FireRateBonus
		return tier.fireInterval / (1 + math.max(0, bonus))
	end
	return tier.fireInterval
end

function BulletPassiveRules.GetBulletHitDamage(tier: GameData.WeaponConfig, scatterIndex: number, pierceHitIndex: number): number
	local passive = GetPassiveConfig()
	local base = tier.damage
	if scatterIndex > 0 and tier.extraDamageRatio > 0 then
		base *= tier.extraDamageRatio
	end
	if tier.passiveOverload > 0 then
		local overloadRow = GetPassiveRow("Overload", tier.passiveOverload)
		local dmgBonus = if overloadRow then overloadRow.damageRatio else (passive.Overload or DefaultPassive.Overload).DamageBonus
		base *= (1 + math.max(0, dmgBonus))
	end
	if tier.passiveIonCannon > 0 then
		local ionRow = GetPassiveRow("IonCannon", tier.passiveIonCannon)
		local mult = if ionRow
			then ionRow.damageRatio
			else GetLevelValue((passive.IonCannon or DefaultPassive.IonCannon).DamageMultiplierByLevel, tier.passiveIonCannon, 1.15)
		base *= mult
	elseif pierceHitIndex > 0 then
		local pierceRow = GetPassiveRow("Pierce", 1)
		local decayRate = if pierceRow then pierceRow.decayRate else (passive.Pierce or DefaultPassive.Pierce).DamageDecayPerHit
		local minRatio = if pierceRow then pierceRow.minRatio else (passive.Pierce or DefaultPassive.Pierce).MinDamageRatio
		local ratio = math.max(minRatio, 1 - pierceHitIndex * decayRate)
		base *= ratio
	end
	return math.max(1, math.round(base))
end

function BulletPassiveRules.GetFireBurnParams(tier: GameData.WeaponConfig): (number?, number?, number?)
	if tier.passiveFire <= 0 then
		return nil, nil, nil
	end
	local row = GetPassiveRow("Fire", tier.passiveFire)
	if row then
		local dmgPerTick = math.max(1, math.round(tier.damage * row.damageRatio))
		return dmgPerTick, row.tickInterval, row.duration
	end
	local fireCfg = GetPassiveConfig().Fire or DefaultPassive.Fire
	local ratio = GetLevelValue(fireCfg.DamageRatioByLevel, tier.passiveFire, 0.2)
	local dmgPerTick = math.max(1, math.round(tier.damage * ratio))
	return dmgPerTick, fireCfg.TickInterval, fireCfg.Duration
end

function BulletPassiveRules.GetFreezeParams(tier: GameData.WeaponConfig): (number?, number?)
	if tier.passiveFreeze <= 0 then
		return nil, nil
	end
	local row = GetPassiveRow("Freeze", tier.passiveFreeze)
	if row then
		return row.duration, row.slowFactor
	end
	local freezeCfg = GetPassiveConfig().Freeze or DefaultPassive.Freeze
	return freezeCfg.Duration, freezeCfg.SlowFactor
end

function BulletPassiveRules.GetChainLightningParams(tier: GameData.WeaponConfig): (number?, number?, number?, number?)
	if tier.passiveLightning <= 0 then
		return nil, nil, nil, nil
	end
	local row = GetPassiveRow("ChainLightning", tier.passiveLightning)
	if row then
		local baseDamage = math.max(1, math.round(tier.damage * row.damageRatio))
		return row.maxJumps, baseDamage, row.jumpRadius, row.decayRate
	end
	local chainCfg = GetPassiveConfig().ChainLightning or DefaultPassive.ChainLightning
	local maxJumps = GetLevelValue(chainCfg.MaxJumpsByLevel, tier.passiveLightning, 3)
	local ratio = GetLevelValue(chainCfg.DamageRatioByLevel, tier.passiveLightning, 0.55)
	local baseDamage = math.max(1, math.round(tier.damage * ratio))
	return maxJumps, baseDamage, chainCfg.JumpRadius, chainCfg.DecayPerJump
end

function BulletPassiveRules.GetBulletRadiusBonus(tier: GameData.WeaponConfig): number
	if tier.passiveIonCannon > 0 then
		local row = GetPassiveRow("IonCannon", tier.passiveIonCannon)
		if row then
			return row.jumpRadius
		end
		local ion = GetPassiveConfig().IonCannon or DefaultPassive.IonCannon
		return ion.HitRadiusBonus
	end
	return 0
end

function BulletPassiveRules.GetOverloadEffectDuration(): number
	local row = GetPassiveRow("Overload", 1)
	if row then
		return row.duration
	end
	local overload = GetPassiveConfig().Overload or DefaultPassive.Overload
	return overload.EffectDuration
end

function BulletPassiveRules.GetChainBeamDuration(): number
	local row = GetPassiveRow("ChainLightning", 1)
	if row then
		return row.duration
	end
	local chainCfg = GetPassiveConfig().ChainLightning or DefaultPassive.ChainLightning
	return chainCfg.BeamDuration
end

function BulletPassiveRules.GetDefaultFreezeSlowFactor(): number
	local row = GetPassiveRow("Freeze", 1)
	if row then
		return row.slowFactor
	end
	local freezeCfg = GetPassiveConfig().Freeze or DefaultPassive.Freeze
	return freezeCfg.SlowFactor
end

return BulletPassiveRules
