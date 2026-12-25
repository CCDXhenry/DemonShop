-- 离线单元测试：钻石结算按夜发钻、首次保底、幂等防重、永久升级扣钻与局内倍率计算
--!strict
local Config = require("./GameConfig")
local SaveRules = require("./SaveRules")
local ProfileRules = require("./PlayerProfileRules")

local function assertClose(a: number, b: number, msg: string): ()
	assert(math.abs(a - b) < 1e-6, string.format("%s (got %s, expected %s)", msg, tostring(a), tostring(b)))
end

-- 1. 按夜数发钻与首次保底表
local expectedNormal = { [0] = 1, [1] = 3, [2] = 5, [3] = 8, [4] = 11, [5] = 14, [6] = 18, [7] = 25 }
for nights = 0, 7 do
	local amtNormal, consumeNormal = ProfileRules.ComputeSettlementDiamondReward(nights, true, true)
	assert(amtNormal == expectedNormal[nights] and not consumeNormal, "Repeat normal reward mismatch at night " .. tostring(nights))

	local amtFirst, consumeFirst = ProfileRules.ComputeSettlementDiamondReward(nights, true, false)
	local expectedFirst = math.max(expectedNormal[nights], 10)
	assert(amtFirst == expectedFirst and consumeFirst == true, "First normal reward mismatch at night " .. tostring(nights))
end

-- 2. 提前离场与第 1 夜未过保底边界
local leaveN0, consumeN0 = ProfileRules.ComputeSettlementDiamondReward(0, false, false)
assert(leaveN0 == 0 and not consumeN0, "Early leave on night 1 (0 survived) must grant 0 and preserve first claim")

local leaveN0Repeat, consumeN0Repeat = ProfileRules.ComputeSettlementDiamondReward(0, false, true)
assert(leaveN0Repeat == 0 and not consumeN0Repeat, "Repeat early leave on night 1 (0 survived) must grant 0")

local leaveN1, consumeN1 = ProfileRules.ComputeSettlementDiamondReward(1, false, false)
assert(leaveN1 == 10 and consumeN1 == true, "Early leave after 1 survived night must grant 10 floor and consume first claim")

-- 3. 结算发奖幂等防重发
local d = Config.CreateDefaultDiamondData()
assert(ProfileRules.ApplySettlementDiamondReward(d, "round-A", 10, true) == true, "First apply round-A should succeed")
assert(d.diamonds == 10 and d.firstSettlementClaimed == true, "Diamonds=10 and firstSettlementClaimed=true expected")
assert(ProfileRules.ApplySettlementDiamondReward(d, "round-A", 10, true) == false, "Duplicate round-A must be rejected")
assert(d.diamonds == 10, "Duplicate round-A must not double credit")

-- 3b. 已结算轮次差额补发（提前离场后终局正常结算补差）
local dDelta = Config.CreateDefaultDiamondData()
assert(ProfileRules.ApplySettlementDiamondDelta(dDelta, "round-unsettled", 5, false) == false, "Delta on unsettled round must be rejected")
assert(ProfileRules.ApplySettlementDiamondReward(dDelta, "round-early", 0, false) == true, "Early 0 reward marks round settled")
assert(ProfileRules.ApplySettlementDiamondDelta(dDelta, "round-early", 0, false) == false, "Zero delta without first claim must return false")
assert(ProfileRules.ApplySettlementDiamondDelta(dDelta, "round-early", 10, true) == true, "Delta with first claim must succeed")
assert(dDelta.diamonds == 10 and dDelta.firstSettlementClaimed == true, "Delta must credit 10 and mark first claim")
assert(ProfileRules.ApplySettlementDiamondDelta(dDelta, "round-early", 0, true) == false, "Zero delta after first claim consumed must return false")
assert(ProfileRules.ApplySettlementDiamondDelta(dDelta, "round-early", 15, false) == true, "Subsequent higher delta must succeed")
assert(dDelta.diamonds == 25, "Total diamonds after second delta should be 25")

-- 3c. Day 1 提前离场跳过写 settledRoundIds 后，同局正常结算应正确发放首次保底并消费 firstSettlementClaimed
local dEarlySkip = Config.CreateDefaultDiamondData()
local earlyAmt, earlyConsume = ProfileRules.ComputeSettlementDiamondReward(0, false, dEarlySkip.firstSettlementClaimed == true)
assert(earlyAmt == 0 and not earlyConsume, "Day 1 early leave must return (0, false)")
-- 模拟 HorrorManager.SettleEarlyLeaveForPlayer 对 (0, false) 不写入 settledRoundIds
assert(table.find(dEarlySkip.settledRoundIds, "round-day1-skip") == nil, "Skipped round must not pollute settledRoundIds")
local normalAmt, normalConsume = ProfileRules.ComputeSettlementDiamondReward(0, true, dEarlySkip.firstSettlementClaimed == true)
assert(normalAmt == 10 and normalConsume == true, "Normal Day 1 settlement must grant first-settlement floor")
assert(ProfileRules.ApplySettlementDiamondReward(dEarlySkip, "round-day1-skip", normalAmt, normalConsume) == true, "Normal apply after skipped early leave must succeed")
assert(dEarlySkip.diamonds == 10 and dEarlySkip.firstSettlementClaimed == true, "First settlement floor must be credited and consumed")

-- 4. 待补发队列核销
assert(ProfileRules.QueuePendingDiamondReward(d, "round-B", 8, false) == true, "Queue round-B should succeed")
assert(ProfileRules.QueuePendingDiamondReward(d, "round-B", 8, false) == false, "Duplicate queue round-B rejected")
assert(ProfileRules.FlushPendingDiamondRewards(d) == 8, "Flush pending should grant 8")
assert(d.diamonds == 18, "Total diamonds after flush should be 18")
assert(ProfileRules.FlushPendingDiamondRewards(d) == 0, "Second flush must grant 0")

-- 5. 永久升级购买、余额不足提示、满级拦截、越级拦截与连点幂等
local dShop = Config.CreateDefaultDiamondData()
dShop.diamonds = 10

local okPoor, errPoor, shortagePoor = ProfileRules.CanPurchasePermanentUpgrade(dShop, "startingCoins", 0)
assert(okPoor == true and errPoor == nil and shortagePoor == 0, "Should afford Lv.1 with 10 diamonds")

-- 模拟 10 钻快速连点同一请求与不同请求
local ok1, err1 = ProfileRules.ApplyPermanentUpgradePurchase(dShop, "startingCoins", 0, "req-1")
assert(ok1 == true and err1 == nil and dShop.diamonds == 0 and dShop.upgrades.startingCoins == 1, "Lv.1 purchase must succeed")

local okDup, errDup = ProfileRules.ApplyPermanentUpgradePurchase(dShop, "startingCoins", 0, "req-1")
assert(okDup == true and errDup == "DuplicateRequest" and dShop.diamonds == 0 and dShop.upgrades.startingCoins == 1, "Duplicate requestId must be idempotent")

local okSpam, errSpam = ProfileRules.ApplyPermanentUpgradePurchase(dShop, "startingCoins", 0, "req-2")
assert(okSpam == false and errSpam == "LevelMismatch", "Stale expectedLevel must fail with LevelMismatch")

local okShort, errShort, shortageAmt = ProfileRules.ApplyPermanentUpgradePurchase(dShop, "brushSpeed", 0, "req-3")
assert(okShort == false and errShort == "InsufficientDiamonds" and shortageAmt == 10, "0 diamonds needs 10 more for Lv.1")

-- 升满一项（总计 200 钻）
dShop.diamonds = 200
local expectedCosts = { 10, 20, 35, 55, 80 }
for lv = 0, 4 do
	assert(ProfileRules.GetPermanentUpgradeNextCost("brushSpeed", lv) == expectedCosts[lv + 1], "Cost curve mismatch")
	local okLv = ProfileRules.ApplyPermanentUpgradePurchase(dShop, "brushSpeed", lv, "req-brush-" .. tostring(lv))
	assert(okLv == true, "Upgrade brushSpeed failed at lv " .. tostring(lv))
end
assert(dShop.diamonds == 0 and dShop.upgrades.brushSpeed == 5, "Maxed brushSpeed should consume 200 diamonds")
local okMax, errMax = ProfileRules.ApplyPermanentUpgradePurchase(dShop, "brushSpeed", 5, "req-brush-6")
assert(okMax == false and errMax == "MaxLevel", "Buying past Lv.5 must fail with MaxLevel")

-- 6. 局内效果计算（按装备笔刷皮肤 + 局外升级乘法叠加）
assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier(false, 0), 1.00, "No brush, Lv.0")
assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier(false, 5), 1.25, "No brush, Lv.5")
assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier(true, 0), 1.30, "MasterBrush, Lv.0")
assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier(true, 5), 1.625, "MasterBrush, Lv.5 multiplicative")

assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier("Default", 0), 1.00, "Default ritual speed Lv.0")
assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier("BloodMoon", 5), 1.25, "BloodMoon ritual speed Lv.5")
assertClose(ProfileRules.ComputeWallRitualSpeedMultiplier("MasterAbyss", 5), 1.625, "MasterAbyss ritual speed Lv.5")
assertClose(ProfileRules.ComputePaintSpeedMultiplier("Default", 0), 1.00, "Default paint speed Lv.0")
assertClose(ProfileRules.ComputePaintSpeedMultiplier("BloodMoon", 5), 1.25, "BloodMoon paint speed Lv.5")
assertClose(ProfileRules.ComputePaintSpeedMultiplier("MasterAbyss", 5), 1.25, "MasterAbyss paint speed Lv.5")
assertClose(ProfileRules.ComputePaintRadius("Default"), Config.Paint.Brush.Radius, "Default paint radius")
assertClose(ProfileRules.ComputePaintRadius("BloodMoon"), Config.Paint.Brush.Radius, "BloodMoon paint radius")
assertClose(ProfileRules.ComputePaintRadius("MasterAbyss"), Config.Paint.Brush.Radius, "MasterAbyss paint radius")
assertClose(ProfileRules.ComputePaintRadius("Default", 1.6), Config.Paint.Brush.Radius * 1.6, "Default paint radius with Lv.5 range")
assertClose(ProfileRules.ComputeWallRitualRadiusScale("Default"), 1.00, "Default ritual radius scale")
assertClose(ProfileRules.ComputeWallRitualRadiusScale("BloodMoon"), 1.00, "BloodMoon ritual radius scale")
assertClose(ProfileRules.ComputeWallRitualRadiusScale("MasterAbyss"), 1.35, "MasterAbyss ritual radius scale")
assertClose(ProfileRules.ComputeWallRitualRadiusScale("Default", 1.15), 1.15, "Default ritual radius scale with Lv.2 range")
assertClose(ProfileRules.ComputeWallRitualRadiusScale("MasterAbyss", 1.6), 2.16, "MasterAbyss ritual radius scale with Lv.5 range")
assert(ProfileRules.GetBrushBatchBonus("Default") == 0, "Default batch bonus")
assert(ProfileRules.GetBrushBatchBonus("BloodMoon") == 0, "BloodMoon batch bonus")
assert(ProfileRules.GetBrushBatchBonus("MasterAbyss") == 1, "MasterAbyss batch bonus")

assert(ProfileRules.ApplyBonusAttackDamage(100, 0) == 100, "Lv.0 bonus damage")
assert(ProfileRules.ApplyBonusAttackDamage(100, 1) == 103, "Lv.1 bonus damage")
assert(ProfileRules.ApplyBonusAttackDamage(100, 5) == 115, "Lv.5 bonus damage")

-- 7. SaveRules 校验、旧档兼容与深拷贝
local legacyProfile = SaveRules.New(1700000000)
legacyProfile.diamondData = nil
local validLegacy, legacyReason = SaveRules.Validate(legacyProfile)
assert(validLegacy, "Legacy profile without diamondData must validate: " .. tostring(legacyReason))
local copiedLegacy = SaveRules.Copy(legacyProfile)
assert(copiedLegacy.diamondData ~= nil and copiedLegacy.diamondData.diamonds == 0, "Copy must backfill default diamondData")
assert(SaveRules.Equal(legacyProfile, copiedLegacy), "Equal must treat nil and default diamondData as equivalent")

copiedLegacy.diamondData = dShop
local validFull, fullReason = SaveRules.Validate(copiedLegacy)
assert(validFull, "Full profile with diamondData must validate: " .. tostring(fullReason))
local copiedFull = SaveRules.Copy(copiedLegacy)
assert(SaveRules.Equal(copiedLegacy, copiedFull), "Copied full profile must equal original")

print("PASS: test_diamond_upgrades (all diamond & permanent upgrade rules verified)")
