-- 验证个人升级档位、购买边界、独立分账与耐力计算
local Rules = require("./PersonalUpgradeRules")
local Config = require("./GameConfig")
local GameData = require("./GameData")
local first, second = Rules.New(), Rules.New()
local total = 0
for _, category in GameData.GetPersonalUpgradeOrder() do
	assert(first[category] == 1 and second[category] == 1)
	local maxLevel = GameData.GetMaxUpgradeLevel(category)
	assert(maxLevel >= 2)
	for level = 2, maxLevel do
		local cost = GameData.GetUpgradeCost(category, level)
		assert(cost ~= nil)
		assert(Rules.GetPurchaseCost(first, category, level) == cost)
		assert(Rules.IsAffordable(first, category, cost))
		assert(not Rules.IsAffordable(first, category, cost - 1))
		total += cost
		first[category] = level
	end
	assert(not Rules.IsAffordable(first, category, math.huge))
	assert(second[category] == 1)
end
assert(total == 135760)
assert(GameData.GetWeaponById(1).model == "Gun4_0")
assert(GameData.GetWeaponLevelByModel("Gun17_3") == 12)
assert(#GameData.GetAllWeapons() == 12)
assert(GameData.GetCarryToolById(1).capacity == 1 and GameData.GetCarryToolById(1).previewModel == "T0" and GameData.GetCarryToolById(4).capacity == 14 and GameData.GetCarryToolById(5).capacity == 20)
assert(GameData.GetPersonalAbilityById(1).category == "moveSpeed" and GameData.GetPersonalAbilityById(15).sellBonus == 1)
assert(GameData.GetUpgradeCost("unknown", 2) == nil and GameData.GetMaxUpgradeLevel("unknown") == 0)
for _, level in {-1, 0, 1, 2.5, 3, 0/0, math.huge, "2"} do
	assert(Rules.GetPurchaseCost(second, "moveSpeed", level) == nil)
end
assert(Rules.GetPurchaseCost(second, "unknown", 2) == nil)
assert(Rules.ComputePlayerPayout(101, 3) == 126)
assert(Rules.ComputePlayerPayout(300, second.sellBonus) == 300)
assert(Rules.ComputePlayerPayout(300, first.sellBonus) == 600)
assert(Rules.GetMoveTier(5).unlimited and Rules.GetMoveTier(5).sprint == 38)
assert(Rules.StepStamina(1, 0, true, false, 1) == 0)
assert(Rules.StepStamina(0, 0, false, false, 1) > 0)
assert(Rules.StepStamina(0, 0, true, true, 1) == Config.Sprint.stamina)
local R = require("@lune/roblox")
local dir = R.Vector3.new(0, 0, -1)
assert(Rules.GetWeaponPelletCount(1) == 1)
assert(Rules.GetWeaponPelletCount(4) == 3)
assert(Rules.GetWeaponPelletCount(9) == 3)
assert(Rules.GetBulletDamage(1, 0) == 10)
assert(Rules.GetBulletDamage(4, 0) == 16)
assert(Rules.GetBulletDamage(4, 1) == 11)
assert(Rules.GetBulletDamage(11, 0) == 35)
assert(Rules.GetBulletLifetime(1) == GameData.GetWeaponByLevel(1).range / Config.BulletSpeed)
local rotated = Rules.RotateDirectionYaw(dir, math.rad(15))
assert(rotated.Magnitude > 0.99 and math.abs(rotated.X) > 0.25 and rotated.Z < 0)
assert(Rules.RemainingNpcHp(30, 0, 15) == 15 and Rules.RemainingNpcHp(15, 1, 15) == 0)
assert(Rules.RemainingNpcHp(nil, 2, 10) == 0)
assert(Config.StreetPopulation == 18 and Config.SpawnInterval == 2 and Config.MaximumBodies == 60)

-- 打手独立升级规则验证
local BruteRules = require("./BruteUpgradeRules")
local bState = BruteRules.New()
assert(bState[1].weapon == 1 and bState[1].carryTool == 1)
assert(bState[2].weapon == 1 and bState[2].carryTool == 1)
assert(#GameData.GetBruteUpgradeOrder() == 2)
assert(GameData.GetBruteMaxUpgradeLevel("weapon") == 12)
assert(GameData.GetBruteMaxUpgradeLevel("carryTool") == 5)
assert(BruteRules.GetPurchaseCost(bState[1], "weapon", 2) == GameData.GetBruteUpgradeCost("weapon", 2))
assert(BruteRules.GetPurchaseCost(bState[1], "weapon", 3) == nil)
assert(BruteRules.IsAffordable(bState[1], "carryTool", GameData.GetBruteUpgradeCost("carryTool", 2) :: number))
assert(not BruteRules.IsAffordable(bState[1], "carryTool", (GameData.GetBruteUpgradeCost("carryTool", 2) :: number) - 1))
assert(BruteRules.GetCarryTier(5).capacity == 20)
assert(BruteRules.GetWeaponPelletCount(4) == 3)
assert(BruteRules.GetBulletDamage(4, 0) == 16 and BruteRules.GetBulletDamage(4, 1) == 11)
assert(BruteRules.GetBulletLifetime(1) == GameData.GetBruteWeaponByLevel(1).range / Config.BulletSpeed)
bState[1].weapon = 5
assert(bState[2].weapon == 1)
local clonedBrutes = BruteRules.CloneState(bState)
clonedBrutes[1].weapon = 2
assert(bState[1].weapon == 5)

print("Personal upgrade and M8 combat rules passed")
