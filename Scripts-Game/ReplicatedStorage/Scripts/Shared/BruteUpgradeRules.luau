-- 打手升级档位、顺序购买、武器弹道与容量查询纯规则
--!strict
local Config = require(script.Parent.GameConfig)
local GameData = require(script.Parent.GameData)

local BruteUpgradeRules = {}
export type BruteLevels = { [string]: number }
export type BruteUpgradeState = { [number]: BruteLevels }

function BruteUpgradeRules.New(): BruteUpgradeState
	local state: BruteUpgradeState = {}
	for variant = 1, 2 do
		local levels: BruteLevels = {}
		for _, category in GameData.GetBruteUpgradeOrder() do
			levels[category] = 1
		end
		state[variant] = levels
	end
	return state
end

function BruteUpgradeRules.Reset(state: BruteUpgradeState): ()
	local order = GameData.GetBruteUpgradeOrder()
	for variant = 1, 2 do
		local levels = state[variant]
		if not levels then
			levels = {}
			state[variant] = levels
		else
			table.clear(levels)
		end
		for _, category in order do
			levels[category] = 1
		end
	end
	for variant in state do
		if variant ~= 1 and variant ~= 2 then
			state[variant] = nil
		end
	end
end

function BruteUpgradeRules.CloneState(state: BruteUpgradeState): BruteUpgradeState
	local cloned: BruteUpgradeState = {}
	for variant, levels in state do
		cloned[variant] = table.clone(levels)
	end
	return cloned
end

function BruteUpgradeRules.GetPurchaseCost(levels: BruteLevels, category: unknown, expectedNextLevel: unknown): number?
	if typeof(category) ~= "string" or typeof(expectedNextLevel) ~= "number" then
		return nil
	end
	local maxLevel = GameData.GetBruteMaxUpgradeLevel(category)
	local current = levels[category]
	if maxLevel < 2 or not current or current < 1 or current % 1 ~= 0 or expectedNextLevel ~= current + 1 then
		return nil
	end
	return GameData.GetBruteUpgradeCost(category, expectedNextLevel)
end

function BruteUpgradeRules.IsAffordable(levels: BruteLevels, category: string, coins: number): boolean
	local cost = BruteUpgradeRules.GetPurchaseCost(levels, category, (levels[category] or 0) + 1)
	return cost ~= nil and coins >= cost and coins <= Config.Player.Economy.MaximumCoins and coins % 1 == 0
end

function BruteUpgradeRules.GetWeaponTier(level: number): GameData.WeaponConfig
	return GameData.GetBruteWeaponByLevel(level)
end

function BruteUpgradeRules.IsMeleeWeapon(level: number): boolean
	return GameData.IsMeleeWeapon(BruteUpgradeRules.GetWeaponTier(level))
end

function BruteUpgradeRules.IsProjectileWeapon(level: number): boolean
	return GameData.IsProjectileWeapon(BruteUpgradeRules.GetWeaponTier(level))
end

function BruteUpgradeRules.IsHitscanWeapon(level: number): boolean
	return GameData.IsHitscanWeapon(BruteUpgradeRules.GetWeaponTier(level))
end

function BruteUpgradeRules.GetCarryTier(level: number): GameData.CarryToolConfig
	return GameData.GetBruteCarryToolByLevel(level)
end

function BruteUpgradeRules.IsSameWeaponGroup(levelA: number, levelB: number): boolean
	return GameData.IsSameBruteWeaponGroup(levelA, levelB)
end

function BruteUpgradeRules.IsSameCarryGroup(levelA: number, levelB: number): boolean
	return GameData.IsSameBruteCarryToolGroup(levelA, levelB)
end

function BruteUpgradeRules.GetWeaponPelletCount(level: number): number
	local tier = BruteUpgradeRules.GetWeaponTier(level)
	return 1 + math.max(0, tier.pelletHalfCount) * 2
end

function BruteUpgradeRules.GetBulletDamage(level: number, scatterIndex: number): number
	local tier = BruteUpgradeRules.GetWeaponTier(level)
	if scatterIndex <= 0 then
		return tier.damage
	end
	local ratio = if tier.extraDamageRatio > 0 then tier.extraDamageRatio else 1
	return math.max(1, math.round(tier.damage * ratio))
end

function BruteUpgradeRules.GetBulletLifetime(level: number): number
	local tier = BruteUpgradeRules.GetWeaponTier(level)
	local speed = math.max(Config.Combat.Gun.BulletSpeed, 1)
	return math.clamp(tier.range / speed, 0.1, Config.Combat.Gun.MaxLifetime)
end

return BruteUpgradeRules
