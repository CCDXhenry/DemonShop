-- 个人升级档位、顺序购买、独立分红和耐力的纯规则
--!strict
local Config = require(script.Parent.GameConfig)
local GameData = require(script.Parent.GameData)
local ProfileRules = require(script.Parent.PlayerProfileRules)

local Rules = {}
export type Levels = { [string]: number }

function Rules.New(): Levels
	local levels: Levels = {}
	for _, category in GameData.GetPersonalUpgradeOrder() do
		levels[category] = 1
	end
	return levels
end

function Rules.GetPurchaseCost(levels: Levels, category: unknown, expectedNextLevel: unknown): number?
	if typeof(category) ~= "string" or typeof(expectedNextLevel) ~= "number" then
		return nil
	end
	local maxLevel = GameData.GetMaxUpgradeLevel(category)
	local current = levels[category]
	if maxLevel < 2 or not current or current < 1 or current % 1 ~= 0 or expectedNextLevel ~= current + 1 then
		return nil
	end
	return GameData.GetUpgradeCost(category, expectedNextLevel)
end

function Rules.IsAffordable(levels: Levels, category: string, coins: number): boolean
	local cost = Rules.GetPurchaseCost(levels, category, (levels[category] or 0) + 1)
	return cost ~= nil and coins >= cost and coins <= Config.Player.Economy.MaximumCoins and coins % 1 == 0
end

function Rules.GetRuneRangeBonus(level: number): number
	return GameData.GetRuneRangeTier(level).runeRangeBonus
end

function Rules.GetRuneRangeMultiplier(level: number): number
	return 1 + Rules.GetRuneRangeBonus(level)
end

function Rules.GetRuneBatch(level: number): number
	return GameData.GetRuneBatchTier(level).runeBatch
end

function Rules.GetEffectiveRuneBatch(level: number, brushSkinOrMaster: (string | boolean)?): number
	local base = Rules.GetRuneBatch(level)
	local bonus = ProfileRules.GetBrushBatchBonus(brushSkinOrMaster)
	if bonus > 0 then
		return math.min(Config.PermanentTuning.MasterBrushMaxSlots, base + bonus)
	end
	return base
end

function Rules.GetSellBonus(level: number): number
	return GameData.GetSellBonusTier(level).sellBonus
end

function Rules.GetWeaponTier(level: number): GameData.WeaponConfig
	return GameData.GetWeaponByLevel(level)
end

function Rules.IsMeleeWeapon(level: number): boolean
	return GameData.IsMeleeWeapon(Rules.GetWeaponTier(level))
end

function Rules.IsProjectileWeapon(level: number): boolean
	return GameData.IsProjectileWeapon(Rules.GetWeaponTier(level))
end

function Rules.IsHitscanWeapon(level: number): boolean
	return GameData.IsHitscanWeapon(Rules.GetWeaponTier(level))
end

function Rules.WeaponLevel(name: string): number?
	return GameData.GetWeaponLevelByModel(name)
end

function Rules.IsWeaponTool(inst: Instance?): boolean
	return inst ~= nil and inst:IsA("Tool") and GameData.IsWeaponModel(inst.Name)
end

function Rules.ResolveWeaponLevel(tool: Tool?, fallbackCharacter: Model?): number?
	if not tool or not GameData.IsWeaponModel(tool.Name) then
		return nil
	end
	local attrLevel = tool:GetAttribute("WeaponLevel")
	if typeof(attrLevel) == "number" and attrLevel >= 1 and attrLevel % 1 == 0 then
		local maxLevel = GameData.GetMaxUpgradeLevel("weapon")
		if attrLevel <= maxLevel then
			local tier = GameData.GetWeaponByLevel(attrLevel)
			if tier.model == tool.Name then
				return attrLevel
			end
		end
	end
	local char = fallbackCharacter
	if not char and tool.Parent and tool.Parent:IsA("Model") then
		char = tool.Parent
	end
	if char then
		local charLevel = char:GetAttribute("Upgrade_weapon")
		if typeof(charLevel) == "number" and charLevel >= 1 and charLevel % 1 == 0 then
			local maxLevel = GameData.GetMaxUpgradeLevel("weapon")
			if charLevel <= maxLevel then
				local tier = GameData.GetWeaponByLevel(charLevel)
				if tier.model == tool.Name then
					return charLevel
				end
			end
		end
	end
	return GameData.GetWeaponLevelByModel(tool.Name)
end

function Rules.IsSameWeaponGroup(levelA: number, levelB: number): boolean
	return GameData.IsSameWeaponGroup(levelA, levelB)
end

function Rules.IsSameCarryGroup(levelA: number, levelB: number): boolean
	return GameData.IsSameCarryToolGroup(levelA, levelB)
end

function Rules.FindWeapon(container: Instance?): Tool?
	if container then
		for _, child in container:GetChildren() do
			if child:IsA("Tool") and GameData.IsWeaponModel(child.Name) then return child end
		end
	end
	return nil
end

function Rules.GetWeaponPelletCount(level: number): number
	local tier = Rules.GetWeaponTier(level)
	return 1 + math.max(0, tier.pelletHalfCount) * 2
end

function Rules.GetBulletDamage(level: number, scatterIndex: number): number
	local tier = Rules.GetWeaponTier(level)
	if scatterIndex <= 0 then
		return tier.damage
	end
	local ratio = if tier.extraDamageRatio > 0 then tier.extraDamageRatio else 1
	return math.max(1, math.round(tier.damage * ratio))
end

function Rules.GetBulletLifetime(level: number): number
	local tier = Rules.GetWeaponTier(level)
	local speed = math.max(Config.Combat.Gun.BulletSpeed, 1)
	return math.clamp(tier.range / speed, 0.1, Config.Combat.Gun.MaxLifetime)
end

function Rules.RotateDirectionYaw(direction: Vector3, yawRadians: number): Vector3
	local cosValue = math.cos(yawRadians)
	local sinValue = math.sin(yawRadians)
	local rotated = Vector3.new(
		direction.X * cosValue - direction.Z * sinValue,
		direction.Y,
		direction.X * sinValue + direction.Z * cosValue
	)
	if rotated.Magnitude < 0.0001 then
		return Vector3.new(0, 0, -1)
	end
	return rotated.Unit
end

function Rules.RemainingNpcHp(hp: number?, hits: number, damage: number, maxHp: number?): number
	local resolvedMaxHp = math.max(1, maxHp or GameData.GetWhiteBodyById().maxHp)
	local before = hp or math.max(0, resolvedMaxHp - hits * GameData.GetBruteWeaponByLevel(1).damage)
	return math.clamp(before - damage, 0, resolvedMaxHp)
end

function Rules.GetCarryTier(level: number): GameData.CarryToolConfig
	return GameData.GetCarryToolByLevel(level)
end

function Rules.ComputePlayerPayout(baseTotal: number, sellLevel: number, hasGoldPouch: boolean?): number
	local mult = if hasGoldPouch then Config.PermanentTuning.GoldPouchSaleMultiplier else 1
	return math.round(baseTotal * (1 + Rules.GetSellBonus(sellLevel)) * mult)
end

function Rules.StepStamina(stamina: number, recoverDelay: number, sprinting: boolean, unlimited: boolean, dt: number): (number, number)
	local sprint = Config.Player.Sprint
	if unlimited then
		return sprint.stamina, 0
	elseif sprinting then
		return math.max(0, stamina - sprint.drainPerSecond * dt), sprint.recoverDelay
	end
	local recoverTime = math.max(0, dt - recoverDelay)
	return math.min(sprint.stamina, stamina + sprint.recoverPerSecond * recoverTime), math.max(0, recoverDelay - dt)
end

return Rules
