-- 特殊恐怖事件纯规则单元测试：昼夜阻塞、调度互斥与回退、浓雾 4 区域、法阵去重擦除与边界竞争、蛋双轨、血量倍率与团灭
--!strict
local HorrorRules = require("./HorrorRules")
local WallRitualPatternData = require("./WallRitualPatternData")

-- 地面召唤必须能随擦除倒退，清除时沉回地面，召唤时交接到剪辑尾帧。
do
	assert(HorrorRules.StepRitualSummonProgress, "Ritual summon pose needs a reversible progress driver")
	local forward = HorrorRules.StepRitualSummonProgress(0.25, 0.80, 0.10, nil)
	assert(forward > 0.25 and forward < 0.80, "Growing progress should advance the pose smoothly")
	local backward = HorrorRules.StepRitualSummonProgress(forward, 0.25, 0.10, nil)
	assert(backward < forward and backward > 0.25, "Erasing the seal should rewind the pose")
	assert(HorrorRules.StepRitualSummonProgress(0.80, 0.80, 1, "Cleared") < 0.01,
		"Cleared seal should return the monster below the floor")
	assert(HorrorRules.StepRitualSummonProgress(0.50, 0.50, 0, "Summoned") == 1,
		"Summon handoff should use the final pose immediately")
end

-- 晚到的前摇按服务器时间直接补进度，进入判定或过期后立即收光。
do
	assert(HorrorRules.ResolveAttackWindupProgress("Windup", 10, 10.5, 9.99) == 0)
	assert(HorrorRules.ResolveAttackWindupProgress("Windup", 10, 10.5, 10.25) == 0.5)
	assert(HorrorRules.ResolveAttackWindupProgress("Windup", 10, 10.5, 10.5) == nil)
	assert(HorrorRules.ResolveAttackWindupProgress("Active", 10, 10.5, 10.25) == nil)
	assert(HorrorRules.ResolveAttackWindupProgress("Recovery", 10, 10.5, 10.25) == nil)
	assert(HorrorRules.ResolveAttackWindupProgress("Windup", nil, nil, 10.25) == nil)
end

-- 1. 昼夜迁移与全部 5 种黎明阻塞源
do
	local clean = HorrorRules.ResolveDayNightTransition("Night", 0, {}, 1)
	assert(clean.nextPhase == "Day" and clean.nextDayIndex == 2 and clean.enteredDay, "Clean night end should enter Day 2")

	for _, reason in { "WallRitual", "MonsterB", "MutatingCorpse", "MonsterEgg", "MonsterC" } do
		local blocked = HorrorRules.ResolveDayNightTransition("Night", 0, { reason :: any }, 1)
		assert(blocked.nextPhase == "DawnBlocked" and blocked.nextDayIndex == 1 and blocked.enteredDawnBlocked, "Must block dawn on " .. reason)
		local stillBlocked = HorrorRules.ResolveDayNightTransition("DawnBlocked", 0, { reason :: any }, 1)
		assert(stillBlocked.nextPhase == "DawnBlocked" and not stillBlocked.enteredDay, "Must stay DawnBlocked")
	end

	local unblocked = HorrorRules.ResolveDayNightTransition("DawnBlocked", 0, {}, 1)
	assert(unblocked.nextPhase == "Day" and unblocked.nextDayIndex == 2 and unblocked.enteredDay, "Clearing blockers should enter Day 2 immediately")
end

-- 2. 夜间互斥调度与空笼回退
do
	local cfg: HorrorRules.ScheduleConfig = {
		FirstCrisisNight = 1,
		MaxCrisesPerNight = 2,
		MinRemainingSecondsToTrigger = 15,
		WallRitualWeight = 50,
		CorpseEggWeight = 50,
	}
	assert(HorrorRules.CanScheduleCrisis({
		phase = "Night", dayIndex = 1, remainingSeconds = 40, nightCrisisCount = 0,
		hasActiveCrisis = false, now = 50, nextAllowedAt = 40,
	}, cfg), "Should allow crisis when idle and cooldown ready")

	assert(not HorrorRules.CanScheduleCrisis({
		phase = "DawnBlocked", dayIndex = 1, remainingSeconds = 0, nightCrisisCount = 0,
		hasActiveCrisis = false, now = 50, nextAllowedAt = 40,
	}, cfg), "DawnBlocked must not trigger new crisis")

	assert(not HorrorRules.CanScheduleCrisis({
		phase = "Night", dayIndex = 1, remainingSeconds = 10, nightCrisisCount = 0,
		hasActiveCrisis = false, now = 50, nextAllowedAt = 40,
	}, cfg), "Remaining below MinRemainingSecondsToTrigger must block")

	assert(not HorrorRules.CanScheduleCrisis({
		phase = "Night", dayIndex = 1, remainingSeconds = 40, nightCrisisCount = 2,
		hasActiveCrisis = false, now = 50, nextAllowedAt = 40,
	}, cfg), "MaxCrisesPerNight must block")

	assert(not HorrorRules.CanScheduleCrisis({
		phase = "Night", dayIndex = 1, remainingSeconds = 40, nightCrisisCount = 1,
		hasActiveCrisis = true, now = 50, nextAllowedAt = 40,
	}, cfg), "Active crisis must block mutually exclusive second crisis")

	assert(HorrorRules.PickCrisisKind(0.99, 50, 50, false) == "WallRitual", "Empty pool/chute must fall back to WallRitual")
	assert(HorrorRules.PickCrisisKind(0.80, 50, 50, true) == "CorpseEgg", "High roll with valid corpse should pick CorpseEgg")
	assert(HorrorRules.PickCrisisKind(0.10, 50, 50, true) == "WallRitual", "Low roll should pick WallRitual")
end

-- 3. 门外累积危险，门内、楼梯与地下室共用连续躲藏计时
do
	local fogCfg: HorrorRules.FogConfig = {
		WarnSeconds = 20,
		ApproachSeconds = 35,
		ChaseSeconds = 50,
		BasementResetSeconds = 10,
	}
	local st = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: any }
	st = HorrorRules.StepFogPlayer(st, "FirstFloor", 20, fogCfg)
	assert(st.dangerSeconds == 20 and st.stage == "Warn", "1F 20s should reach Warn")

	st = HorrorRules.StepFogPlayer(st, "FirstFloor", 30, fogCfg)
	assert(st.dangerSeconds == 50 and st.stage == "Chase", "Outdoors should accumulate to Chase")

	st = HorrorRules.StepFogPlayerWithRate(st, "FirstFloorDoor", 3, fogCfg, 2.5)
	assert(st.dangerSeconds == 50 and st.safeHideSeconds == 3, "Crossing the door must pause danger even at the chase rate")
	st = HorrorRules.StepFogPlayer(st, "Stair", 4, fogCfg)
	assert(st.dangerSeconds == 50 and st.safeHideSeconds == 7, "Stairs must continue the door hide timer")
	local cleared = HorrorRules.StepFogPlayer(st, "BasementSafe", 3, fogCfg)
	assert(cleared.dangerSeconds == 0 and cleared.stage == "Safe", "10s across all indoor zones must clear danger")

	st = HorrorRules.StepFogPlayer(st, "FirstFloor", 1, fogCfg)
	assert(st.dangerSeconds == 51 and st.safeHideSeconds == 0 and st.stage == "Chase", "Going outside early must resume the chase and reset the hide timer")
	st = HorrorRules.StepFogPlayer(st, "FirstFloorDoor", 1, fogCfg)
	assert(st.dangerSeconds == 51 and st.safeHideSeconds == 1, "Re-entering must start a fresh hide timer")
end

-- 4. 墙面法阵 96 格拓扑、多人去重擦除与边界竞争唯一结果
do
	assert(WallRitualPatternData.GetTotalCount() == 96, "Pattern must have 96 ordered cells")
	local template = WallRitualPatternData.GetTemplate("wall-seal")
	assert(template.id == "wall-seal" and #template.cells == 96)
	assert(WallRitualPatternData.GetTemplate("obsolete").id == template.id)
	for index, cell in template.cells do
		assert(cell.id == index and #cell.segments > 0, "Each playable cell must own visible artwork")
	end
	assert(#WallRitualPatternData.FindCellsInRadius(0.01, 0.01, 0.02, template) == 0)
	local firstCell = WallRitualPatternData.GetCells()[1]
	local hits = WallRitualPatternData.FindCellsInRadius(firstCell.u, firstCell.v, 0.085)
	assert(#hits >= 1, "Brush at cell 1 must hit at least cell 1")

	-- 多人同帧提交相同格号 {1, 2, 1, 2}，仅去重扣减一次
	local lit: { [number]: boolean } = {}
	for i = 1, 96 do
		lit[i] = i <= 5
	end
	local _, added, erased, outcome = HorrorRules.StepWallRitualFrame(lit, 96, 0, 0.05, 60, { 1, 2, 1, 2 })
	assert(#erased == 2 and #added == 0 and outcome == nil, "Duplicate cell ids must only erase once")
	assert(HorrorRules.CountLitCells(lit, 96) == 3, "5 - 2 = 3 lit cells remaining")

	-- 边界竞争：只剩 1 格且本帧足够擦除+足够生长，优先擦除清零仅返回 Cleared
	local edgeLit: { [number]: boolean } = { [1] = true }
	local _, _, _, winClear = HorrorRules.StepWallRitualFrame(edgeLit, 96, 0.9, 1.0, 60, { 1 })
	assert(winClear == "Cleared", "Same-frame erase vs growth when cleared first must only trigger Cleared")

	-- 边界竞争：满 95 格无擦除且成长 >=1 格，仅返回 Summoned
	local fullLit: { [number]: boolean } = {}
	for i = 1, 95 do
		fullLit[i] = true
	end
	local _, _, _, winSummon = HorrorRules.StepWallRitualFrame(fullLit, 96, 0.5, 1.0, 60, {})
	assert(winSummon == "Summoned", "Reaching 96 lit cells must trigger Summoned")

	-- 多裂隙脉络邻接生长：擦除某个分支后优先从剩余已点亮格的邻接前沿扩展
	local sigilTemplate = WallRitualPatternData.GetTemplate("wall-seal")
	assert(sigilTemplate.neighbors ~= nil and sigilTemplate.sigil ~= nil, "Default wall-seal must expose multi-rift topology")
	local branchLit: { [number]: boolean } = { [2] = true }
	local _, branchAdded, _, branchOutcome = HorrorRules.StepWallRitualFrame(
		branchLit,
		96,
		0.0,
		1.0,
		60,
		{},
		sigilTemplate.neighbors
	)
	assert(branchOutcome == nil and #branchAdded == 1, "Branch should grow by 1 cell")
	local expectedNbrs = (sigilTemplate.neighbors :: { [number]: { number } })[2]
	local foundNbr = false
	for _, nid in expectedNbrs do
		if nid == branchAdded[1] then
			foundNbr = true
			break
		end
	end
	assert(foundNbr, "Multi-rift growth must extend along live neighbor frontier instead of jumping to cell 1")

	-- 4b. 高精度 64x64 微格位图编解码、圆点精确命中与极小尾段容错清零
	local sigilData = require("./WallRitualSigilData")
	assert(sigilData.MicroTotal >= 400 and sigilData.MicroGridSize == 64, "Micro grid must be baked")
	local microLit: { [number]: boolean } = { [1] = true, [2] = true, [sigilData.MicroTotal] = true }
	local packed = HorrorRules.PackLitBits(microLit, sigilData.MicroTotal)
	local unpacked = HorrorRules.UnpackLitBits(packed, sigilData.MicroTotal)
	assert(unpacked[1] == true and unpacked[2] == true and unpacked[sigilData.MicroTotal] == true and unpacked[3] == nil, "Pack/UnpackLitBits roundtrip must match")

	local gx2 = buffer.readu8(sigilData.MicroCoords, 2)
	local gy2 = buffer.readu8(sigilData.MicroCoords, 3)
	local u2 = (gx2 + 0.5) / sigilData.MicroGridSize
	local v2 = (gy2 + 0.5) / sigilData.MicroGridSize
	local dotHits = HorrorRules.FindMicroCellsInRadius(u2, v2, 0.042, sigilData.MicroGridSize, sigilData.MicroMap)
	local hit2 = false
	for _, mid in dotHits do
		if mid == 2 then
			hit2 = true
		end
		assert(mid ~= 3, "Dot on rift 2 must not erase distant rift 3")
	end
	assert(hit2, "FindMicroCellsInRadius must hit micro cell at dot center")

	-- 无人擦除时即使处于极小残留比例也不自动 Cleared
	local tinyLit: { [number]: boolean } = { [1] = true, [2] = true }
	local _, tinyAdded, tinyErased, tinyNoClear = HorrorRules.StepWallRitualMicroFrame(
		tinyLit,
		sigilData.MicroTotal,
		0,
		0.01,
		60,
		{},
		0.042,
		sigilData.MicroGridSize,
		sigilData.MicroMap,
		sigilData.MicroCoords,
		0.015, 0, 0.2, 0.2
	)
	assert(tinyNoClear == nil and #tinyAdded == 0 and #tinyErased == 0, "Idle frame without erase dots must not auto-clear")

	-- 玩家有效擦除且剩余 <= 1.5% 时触发容错 Cleared
	local gx1 = buffer.readu8(sigilData.MicroCoords, 0)
	local gy1 = buffer.readu8(sigilData.MicroCoords, 1)
	local u1 = (gx1 + 0.5) / sigilData.MicroGridSize
	local v1 = (gy1 + 0.5) / sigilData.MicroGridSize
	local _, _, tolErased, tolOutcome = HorrorRules.StepWallRitualMicroFrame(
		tinyLit,
		sigilData.MicroTotal,
		0,
		0.01,
		60,
		{ { u = u1, v = v1, radiusScale = 1.35 } },
		0.042,
		sigilData.MicroGridSize,
		sigilData.MicroMap,
		sigilData.MicroCoords,
		0.015, 0.2, 0.2, 0.2
	)
	assert(tolOutcome == "Cleared" and #tolErased >= 1 and HorrorRules.CountLitCells(tinyLit, sigilData.MicroTotal) == 0, "Active erase under tolerance must smoothly trigger Cleared")
end

-- 擦除先于增长，且不高于阈值的有效擦除才刷新暂停窗口并清零残留增长预算。
do
	local gridSize = 10
	local total = gridSize ^ 2
	local map = buffer.create(total * 2)
	local coords = buffer.create(total * 2)
	for index = 0, total - 1 do
		buffer.writeu16(map, index * 2, index + 1)
		buffer.writeu8(coords, index * 2, index % gridSize)
		buffer.writeu8(coords, index * 2 + 1, math.floor(index / gridSize))
	end
	local litCells = table.create(total, false)
	for index = 1, 22 do
		litCells[index] = true
	end
	local budget, pause = 0.9, 0
	local function step(dt: number, u: number): (number, number)
		local nextBudget, added, erased, outcome, nextPause = HorrorRules.StepWallRitualMicroFrame(
			litCells, total, budget, dt, 60, { { u = u, v = 0.05 } }, 0.02,
			gridSize, map, coords, 0.015, pause, 0.2, 1.5
		)
		assert(outcome == nil)
		budget, pause = nextBudget, nextPause
		return #added, #erased
	end
	local added, erased = step(0, 0.05)
	assert(erased == 1 and pause == 0 and budget == 0.9, "21% must not pause growth")
	added, erased = step(0.1, 0.15)
	assert(erased == 1 and added == 0 and budget == 0 and pause == 1.5, "Reaching 20% must pause in the same frame and clear budget")
	added, erased = step(0.1, 0.25)
	assert(erased == 1 and added == 0 and budget == 0 and pause == 1.5, "Another successful hit must refresh the shared pause")
	added, erased = step(0.75, 0.05)
	assert(erased == 0 and added == 0 and math.abs(pause - 0.75) < 1e-6 and budget == 0, "Empty hits must not refresh or accrue growth")
	added, erased = step(0.75, 0.05)
	assert(erased == 0 and added == 0 and pause == 0 and budget == 0, "Paused time must not be made up")
	added, erased = step(0.1, 0.05)
	assert(erased == 0 and added == 0, "Short dt right after pause must not immediately grow from cleared budget")
	added = step(0.6, 0.05)
	assert(added == 1, "Natural growth must resume from zero budget at the original rate")
end

-- 5. 怪物蛋双轨推进与边界竞争
do
	local hp, elapsed, res = HorrorRules.StepEggFrame(100, 10, 52, 25, 2.0)
	assert(hp == 75 and elapsed == 12 and res == nil, "Damage must not pause hatch timer")

	-- 同一帧同时到 0 HP 和孵化满时长：唯一结果 Broken 胜出
	local hpWin, _, resWin = HorrorRules.StepEggFrame(20, 51.5, 52, 25, 1.0)
	assert(hpWin == 0 and resWin == "Broken", "Last hit in same frame as hatch must only resolve Broken")

	local hpHatch, elapsedHatch, resHatch = HorrorRules.StepEggFrame(20, 51.5, 52, 0, 1.0)
	assert(hpHatch == 20 and elapsedHatch == 52 and resHatch == "Hatched", "Completing hatch with HP>0 resolves Hatched")
end

-- 6. 血量倍率与团灭判定
do
	assert(HorrorRules.ComputeScaledHp(100, 1, 1, 0.35, 0.10) == 100)
	assert(HorrorRules.ComputeScaledHp(100, 3, 2, 0.35, 0.10) == math.ceil(100 * 1.70 * 1.10))

	assert(not HorrorRules.ShouldTriggerWipe(3, 1, false), "3 players with 1 alive must not wipe")
	assert(HorrorRules.ShouldTriggerWipe(3, 0, false), "All 3 dead must wipe")
	assert(HorrorRules.ShouldTriggerWipe(1, 0, false), "Solo dead with soloNoWipe=false must wipe")
	assert(not HorrorRules.ShouldTriggerWipe(1, 0, true), "Solo dead with soloNoWipe=true must not wipe")
end

-- 7. 24 小时世界时钟映射、黎明阻塞冻结与室外灯光联动系数
do
	local cycleCfg: HorrorRules.ClockCycleConfig = {
		InitialPhase = "Day",
		DayStartClock = 6.0,
		DayEndClock = 18.0,
		NightEndClock = 5.75,
	}
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", 120, 120, 120, cycleCfg) - 6.0) < 1e-6, "Day start must be 06:00")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", 60, 120, 120, cycleCfg) - 12.0) < 1e-6, "Day mid must be 12:00")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", 0, 120, 120, cycleCfg) - 18.0) < 1e-6, "Day end must be 18:00")

	assert(math.abs(HorrorRules.ComputeWorldClockTime("Night", 120, 120, 120, cycleCfg) - 18.0) < 1e-6, "Night start must be 18:00")
	-- 夜间总跨度 11.75h，中点 18 + 5.875 = 23.875；剩余 0s 时为 5.75 (05:45)
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Night", 60, 120, 120, cycleCfg) - 23.875) < 1e-6, "Night mid must wrap near midnight")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Night", 0, 120, 120, cycleCfg) - 5.75) < 1e-6, "Night end must be 05:45")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("DawnBlocked", 0, 120, 120, cycleCfg) - 5.75) < 1e-6, "DawnBlocked must freeze at 05:45")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("WipeResetting", 0, 120, 120, cycleCfg) - 6.0) < 1e-6, "WipeResetting must reset to DayStartClock")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", 999, 120, 120, cycleCfg) - 6.0) < 1e-6, "Excess remaining seconds must clamp to start")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", -10, 120, 120, cycleCfg) - 18.0) < 1e-6, "Negative remaining seconds must clamp to end")

	local lightCfg: HorrorRules.OutdoorLightConfig = {
		DuskOnStartClock = 17.0,
		DuskOnEndClock = 18.5,
		DawnOffStartClock = 5.5,
		DawnOffEndClock = 6.75,
	}
	assert(HorrorRules.ComputeOutdoorLightFactor(12.0, lightCfg) == 0, "Noon outdoor lights must be off")
	assert(math.abs(HorrorRules.ComputeOutdoorLightFactor(17.75, lightCfg) - 0.5) < 1e-6, "Mid dusk outdoor lights must be 0.5")
	assert(HorrorRules.ComputeOutdoorLightFactor(23.0, lightCfg) == 1, "Midnight outdoor lights must be full on")
	assert(HorrorRules.ComputeOutdoorLightFactor(2.0, lightCfg) == 1, "Late night outdoor lights must be full on")
	assert(math.abs(HorrorRules.ComputeOutdoorLightFactor(6.125, lightCfg) - 0.5) < 1e-6, "Mid dawn outdoor lights must be 0.5")
	assert(HorrorRules.ComputeOutdoorLightFactor(7.0, lightCfg) == 0, "Morning outdoor lights must be off")

	assert(HorrorRules.FormatClockTime(5.75) == "05:45")
	assert(HorrorRules.FormatClockTime(23.9999) == "00:00", "Rounding near midnight must wrap cleanly")

	-- 分段匀速 420s/180s (06:00 -> 22:45 -> 05:45) 与步长/制式/Uniform 模式校验
	local segCfg: HorrorRules.ClockCycleConfig = {
		InitialPhase = "Day",
		DayStartClock = 6.0,
		DayEndClock = 22.75,
		NightEndClock = 5.75,
		DisplayClockMode = "Segmented",
		DisplayClockStepMinutes = 5,
		DisplayClockUse12Hour = false,
	}
	assert(HorrorRules.FormatWorldClockTime("Day", 420, 420, 180, segCfg) == "06:00", "Segmented Day start must be 06:00")
	assert(HorrorRules.FormatWorldClockTime("Day", 210, 420, 180, segCfg) == "14:20", "Segmented Day mid (14:22.5 -> 14:20 at 5m step)")
	assert(HorrorRules.FormatWorldClockTime("Day", 0, 420, 180, segCfg) == "22:45", "Segmented Day end must be 22:45")
	assert(HorrorRules.FormatWorldClockTime("Night", 180, 420, 180, segCfg) == "22:45", "Segmented Night start must be 22:45")
	assert(HorrorRules.FormatWorldClockTime("Night", 90, 420, 180, segCfg) == "02:15", "Segmented Night mid (02:15)")
	assert(HorrorRules.FormatWorldClockTime("Night", 0, 420, 180, segCfg) == "05:45", "Segmented Night end must be 05:45")

	-- 全局匀速 Uniform 模式
	local uniCfg: HorrorRules.ClockCycleConfig = {
		InitialPhase = "Day",
		DayStartClock = 6.0,
		DayEndClock = 22.75,
		NightEndClock = 5.75,
		DisplayClockMode = "Uniform",
		DisplayClockStepMinutes = 1,
		DisplayClockUse12Hour = false,
	}
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", 420, 420, 180, uniCfg) - 6.0) < 1e-6, "Uniform Day start must be 06:00")
	-- 总跨度 23.75h * (420/600) = 16.625h -> 6.0 + 16.625 = 22.625 (22:37.5 -> 22:37)
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Day", 0, 420, 180, uniCfg) - 22.625) < 1e-6, "Uniform Day end must follow global rate")
	assert(HorrorRules.FormatWorldClockTime("Day", 0, 420, 180, uniCfg) == "22:37", "Uniform Day end formatted at 1m step")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Night", 180, 420, 180, uniCfg) - 22.625) < 1e-6, "Uniform Night start must match Day end")
	assert(math.abs(HorrorRules.ComputeWorldClockTime("Night", 0, 420, 180, uniCfg) - 5.75) < 1e-6, "Uniform Night end must be 05:45")
	assert(HorrorRules.FormatWorldClockTime("Night", 0, 420, 180, uniCfg) == "05:45", "Uniform Night end formatted")

	-- 步长向下取整（1 / 5 / 15）与浮点临界值校验
	assert(HorrorRules.FormatClockTime(6.0, 1, false) == "06:00")
	assert(HorrorRules.FormatClockTime(22.75, 1, false) == "22:45")
	assert(HorrorRules.FormatClockTime(22.75, 5, false) == "22:45")
	assert(HorrorRules.FormatClockTime(22.75, 15, false) == "22:45")
	assert(HorrorRules.FormatClockTime(5.75, 15, false) == "05:45")
	assert(HorrorRules.FormatClockTime(6 + 14.99 / 60, 15, false) == "06:00", "14.99m must floor to 06:00 at 15m step")
	assert(HorrorRules.FormatClockTime(6 + 15.0 / 60 - 1e-9, 15, false) == "06:15", "Floating micro-epsilon near 06:15 must snap cleanly")
	assert(HorrorRules.FormatClockTime(6 + 4.9 / 60, 5, false) == "06:00", "4.9m must floor to 06:00 at 5m step")

	-- 12 小时制校验
	assert(HorrorRules.FormatClockTime(0.0, 5, true) == "12:00 AM")
	assert(HorrorRules.FormatClockTime(6.0, 5, true) == "6:00 AM")
	assert(HorrorRules.FormatClockTime(12.0, 5, true) == "12:00 PM")
	assert(HorrorRules.FormatClockTime(22.75, 5, true) == "10:45 PM")

	-- HorrorHudView 胶囊时间显示校验（读取 GameConfig.Horror.Cycle）
	local roblox = require("@lune/roblox")
	local Instance = roblox.Instance
	local HudMod = require("./HorrorHudView")
	local gui = Instance.new("ScreenGui")
	local center = Instance.new("Frame")
	center.Name = "CenterFrame"
	center.Parent = gui
	local topFrame = Instance.new("ImageLabel")
	topFrame.Name = "DayNightTopFrame"
	topFrame.Parent = center
	local dayPhaseText = Instance.new("TextLabel")
	dayPhaseText.Name = "DayPhaseText"
	dayPhaseText.Parent = topFrame

	local hud = HudMod.View.new(gui)
	local lastTextId: string? = nil
	local lastArgs: { string }? = nil
	hud.texts.Bind = function(_, _, desc: { textId: string, args: { string }? })
		lastTextId = desc.textId
		lastArgs = desc.args
	end
	local safeFog = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }
	hud:Update(0.016, 100, 1, "Day", 520, {}, safeFog, false, nil)
	assert(lastTextId == "HorrorDayLabel" and lastArgs and lastArgs[1] == "1/7" and lastArgs[2] == "06:00", "HUD Day start must show 06:00")
	hud:Update(0.016, 520, 1, "Day", 520, {}, safeFog, false, nil)
	assert(lastTextId == "HorrorDayLabel" and lastArgs and lastArgs[1] == "1/7" and lastArgs[2] == "22:45", "HUD Day end must show 22:45")
	hud:Update(0.016, 100, 1, "Night", 280, {}, safeFog, true, nil)
	assert(lastTextId == "HorrorNightLabel" and lastArgs and lastArgs[1] == "1/7" and lastArgs[2] == "22:45", "HUD Night start must show 22:45")
	hud:Update(0.016, 280, 1, "Night", 280, {}, safeFog, true, nil)
	assert(lastTextId == "HorrorNightLabel" and lastArgs and lastArgs[1] == "1/7" and lastArgs[2] == "05:45", "HUD Night end must show 05:45")
	hud:Update(0.016, 285, 1, "DawnBlocked", 280, { "WallRitual" }, safeFog, true, nil)
	assert(lastTextId == "HorrorDawnBlocked" and lastArgs and lastArgs[1] == "1/7", "HUD DawnBlocked must preserve blocked text")
end

-- 8. 视觉锥探测、浓雾加速倍率与危险比例
do
	local roblox = require("@lune/roblox")
	local Vec3 = roblox.Vector3
	local origin = Vec3.new(0, 20, 0)
	local forward = Vec3.new(0, 0, -1)

	-- 正前方射程内应检测到
	assert(HorrorRules.IsPointInVisionCone(origin, forward, Vec3.new(0, 20, -30), 45, 55, 8), "Target straight ahead within range must be visible")
	-- 超过射程不应检测到
	assert(not HorrorRules.IsPointInVisionCone(origin, forward, Vec3.new(0, 20, -50), 45, 55, 8), "Target beyond range must not be visible")
	-- 背后远距离不应检测到
	assert(not HorrorRules.IsPointInVisionCone(origin, forward, Vec3.new(0, 20, 20), 45, 55, 8), "Target behind beyond proximity must not be visible")
	-- 贴身 360° 感知（背后 5 studs）应检测到
	assert(HorrorRules.IsPointInVisionCone(origin, forward, Vec3.new(0, 20, 5), 45, 55, 8), "Target within proximity behind must be detected")
	-- 垂直落差过大不应检测到（例如地下室 vs 一楼）
	assert(not HorrorRules.IsPointInVisionCone(origin, forward, Vec3.new(0, 2, -5), 45, 55, 8), "Target on different floor must not be detected")

	local fogCfg: HorrorRules.FogConfig = {
		WarnSeconds = 20,
		ApproachSeconds = 35,
		ChaseSeconds = 50,
		BasementResetSeconds = 10,
	}
	local st = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" :: any }
	st = HorrorRules.StepFogPlayerWithRate(st, "FirstFloor", 10, fogCfg, 2.5)
	assert(st.dangerSeconds == 25 and st.stage == "Warn", "2.5x rate for 10s should add 25s danger")

	assert(HorrorRules.ComputeFogDangerRatio(0, 50) == 0)
	assert(HorrorRules.ComputeFogDangerRatio(25, 50) == 0.5)
	assert(HorrorRules.ComputeFogDangerRatio(80, 50) == 1)
end

-- 9. 恐怖 HUD 警报强制非循环与团灭清理危险值条
do
	local roblox = require("@lune/roblox")
	local Instance, Color3, UDim2 = roblox.Instance, roblox.Color3, roblox.UDim2
	local HudMod = require("./HorrorHudView")
	local gui = Instance.new("ScreenGui")
	local center = Instance.new("Frame")
	center.Name = "CenterFrame"
	center.Parent = gui
	local topFrame = Instance.new("ImageLabel")
	topFrame.Name = "DayNightTopFrame"
	topFrame.Parent = center
	local blockedBanner = Instance.new("Frame")
	blockedBanner.Name = "BlockedBannerFrame"
	blockedBanner.Visible = true
	blockedBanner.Parent = topFrame
	local fogDanger = Instance.new("Frame")
	fogDanger.Name = "FogDangerFrame"
	fogDanger.Visible = true
	fogDanger.Parent = topFrame
	local fill = Instance.new("Frame")
	fill.Name = "DangerBarFill"
	fill.Size = UDim2.fromScale(0.75, 1)
	fill.Parent = fogDanger
	local alertBanner = Instance.new("ImageLabel")
	alertBanner.Name = "HorrorAlertBanner"
	alertBanner.Visible = false
	alertBanner.Parent = center

	local alertText = Instance.new("TextLabel")
	alertText.Name = "AlertText"
	alertText.Parent = alertBanner
	local alertText = Instance.new("TextLabel")
	alertText.Name = "AlertText"
	alertText.Parent = alertBanner
	local fogBackdrop = Instance.new("ImageLabel")
	fogBackdrop.Name = "FogVignetteBackdrop"
	fogBackdrop.Visible = true
	fogBackdrop.Parent = gui

	local hud = HudMod.View.new(gui)
	table.clear(HudMod.Sound.calls)
	hud:ShowAlert("HorrorFogWarn", Color3.fromRGB(255, 195, 85), 3.0, "AltarLoop")
	assert(#HudMod.Sound.calls == 1 and HudMod.Sound.calls[1].looped == false, "ShowAlert must force looped = false")
	assert(alertBanner.Visible == true, "ShowAlert must show alertBanner")

	hud:ClearTransientAlerts()
	assert(alertBanner.Visible == false, "ClearTransientAlerts must hide alertBanner")
	assert(blockedBanner.Visible == false, "ClearTransientAlerts must hide blockedBannerFrame")
	assert(fogDanger.Visible == false, "ClearTransientAlerts must hide fogDangerFrame")
	assert(fill.Size == UDim2.fromScale(0, 1), "ClearTransientAlerts must reset dangerBarFill size")
	assert(fogBackdrop.Visible == false, "ClearTransientAlerts must hide fogBackdrop")

	-- 10. 浓雾渐晕在 fogActive=true 且 dangerSeconds>0 时点亮并可被 ClearTransientAlerts 清理
	hud:Update(0.1, 100, 1, "Night", 120, {}, { dangerSeconds = 3, safeHideSeconds = 0, stage = "Warn" }, true, nil)
	assert(fogBackdrop.Visible == true, "Update must show fogBackdrop when fogActive=true and dangerSeconds>0")
	hud:ClearTransientAlerts()
	assert(fogBackdrop.Visible == false, "ClearTransientAlerts must hide fogBackdrop after fog vignette")
	hud:Update(0.1, 100, 1, "Night", 120, {}, { dangerSeconds = 3, safeHideSeconds = 0, stage = "Warn" }, false, nil)
	assert(fogBackdrop.Visible == false, "Update must keep fogBackdrop hidden when fogActive=false")
end

-- 11. 怪物攻击配置解析、狂暴攻速缩放、三段锁招阶段与扇形/近身几何判定
do
	local roblox = require("@lune/roblox")
	local Vec3 = roblox.Vector3
	local baseA = {
		AttackOriginHeight = 3.2,
		AttackTriggerRange = 3.8,
		AttackHitRange = 4.9,
		AttackHalfAngleDeg = 60,
		AttackCloseRadius = 2.0,
		AttackVerticalTolerance = 4.8,
		AttackWindupSeconds = 0.50,
		AttackActiveSeconds = 0.14,
		AttackRecoverySeconds = 0.58,
		AttackAnimSpeed = 1.0,
		EnragedAttackSpeedMultiplier = 1.15,
	}
	local cfgDefault = HorrorRules.ResolveMonsterAttackConfig(baseA, nil)
	assert(cfgDefault.triggerRange == 3.8 and cfgDefault.hitRange == 4.9 and cfgDefault.originHeight == 3.2)

	local cfgClamped = HorrorRules.ResolveMonsterAttackConfig(baseA, {
		AttackTriggerRange = 8.0,
		AttackHitRange = 5.0,
		AttackCloseRadius = 99.0,
		AttackHalfAngleDeg = 200,
	})
	assert(cfgClamped.triggerRange == 8.0 and cfgClamped.hitRange == 8.0, "hitRange must clamp >= triggerRange")
	assert(cfgClamped.closeRadius == 8.0 and cfgClamped.halfAngleDeg == 180, "closeRadius and halfAngleDeg must clamp cleanly")

	local w0, a0, r0, s0 = HorrorRules.ComputeAttackTimings(cfgDefault, false)
	assert(math.abs(w0 - 0.50) < 1e-6 and math.abs(a0 - 0.14) < 1e-6 and math.abs(r0 - 0.58) < 1e-6 and s0 == 1.0)
	local w1, a1, r1, s1 = HorrorRules.ComputeAttackTimings(cfgDefault, true)
	assert(math.abs(s1 - 1.15) < 1e-6 and math.abs(w1 - 0.50 / 1.15) < 1e-6 and math.abs(a1 - 0.14 / 1.15) < 1e-6 and math.abs(r1 - 0.58 / 1.15) < 1e-6)

	assert(HorrorRules.ResolveAttackPhase(0.0, 0.50, 0.14, 0.58) == "Windup")
	assert(HorrorRules.ResolveAttackPhase(0.49, 0.50, 0.14, 0.58) == "Windup")
	assert(HorrorRules.ResolveAttackPhase(0.50, 0.50, 0.14, 0.58) == "Active")
	assert(HorrorRules.ResolveAttackPhase(0.63, 0.50, 0.14, 0.58) == "Active")
	assert(HorrorRules.ResolveAttackPhase(0.65, 0.50, 0.14, 0.58) == "Recovery")
	assert(HorrorRules.ResolveAttackPhase(1.23, 0.50, 0.14, 0.58) == nil)

	-- MonsterA RootPart 在脚底 Y=20.2，玩家胸口 Y=23.2（正处于 originHeight=3.2 附近），水平 3.6 <= 3.8 应触发，4.1 > 3.8 不触发
	local mPos = Vec3.new(0, 20.2, 0)
	local mFwd = Vec3.new(0, 0, -1)
	assert(HorrorRules.IsPointInAttackTrigger(mPos, Vec3.new(0, 23.2, -3.6), 3.2, 3.8, 4.8), "Horizontal 3.6 within 3.8 trigger despite 3 stud height offset")
	assert(not HorrorRules.IsPointInAttackTrigger(mPos, Vec3.new(0, 23.2, -4.1), 3.2, 3.8, 4.8), "Horizontal 4.1 exceeds 3.8 trigger")
	assert(not HorrorRules.IsPointInAttackTrigger(mPos, Vec3.new(0, 12.0, -2.0), 3.2, 3.8, 4.8), "Different floor must not trigger")

	-- 扇形命中：正前方 4.6 <= 4.9 命中；绕背 2.5 > 2.0 闪避；背后 1.8 <= 2.0 防穿模命中；超距 5.2 / 跨层未命中
	assert(HorrorRules.IsPointInAttackSector(mPos, mFwd, Vec3.new(0, 23.2, -4.6), 3.2, 4.9, 60, 2.0, 4.8), "Front target within hitRange hits")
	assert(not HorrorRules.IsPointInAttackSector(mPos, mFwd, Vec3.new(0, 23.2, 2.5), 3.2, 4.9, 60, 2.0, 4.8), "Dodged behind beyond closeRadius misses")
	assert(HorrorRules.IsPointInAttackSector(mPos, mFwd, Vec3.new(0, 23.2, 1.8), 3.2, 4.9, 60, 2.0, 4.8), "Clipped inside closeRadius behind still hits")
	assert(not HorrorRules.IsPointInAttackSector(mPos, mFwd, Vec3.new(0, 23.2, -5.2), 3.2, 4.9, 60, 2.0, 4.8), "Beyond hitRange misses")
	assert(not HorrorRules.IsPointInAttackSector(mPos, mFwd, Vec3.new(0, 10.0, -3.0), 3.2, 4.9, 60, 2.0, 4.8), "Vertical out of bounds misses")

	-- 延迟与速度外推 + 非对称双门控攻击触发
	local leadCfg: HorrorRules.TargetLeadConfig = {
		pingScale = 0.5,
		baseSeconds = 0.06,
		minSeconds = 0.06,
		maxSeconds = 0.22,
		maxSpeed = 50.0,
	}
	assert(math.abs(HorrorRules.ComputeTargetLeadSeconds(0, leadCfg) - 0.06) < 1e-6, "Zero ping uses base/min lead")
	assert(math.abs(HorrorRules.ComputeTargetLeadSeconds(0.16, leadCfg) - 0.14) < 1e-6, "160ms ping yields 0.14s lead")
	assert(math.abs(HorrorRules.ComputeTargetLeadSeconds(1.2, leadCfg) - 0.22) < 1e-6, "High ping clamps to maxSeconds")
	assert(math.abs(HorrorRules.ComputeTargetLeadSeconds(-0.5, leadCfg) - 0.06) < 1e-6, "Negative ping falls back to minSeconds")
	assert(math.abs(HorrorRules.ComputeTargetLeadSeconds(0 / 0, leadCfg) - 0.06) < 1e-6, "NaN ping falls back to minSeconds")

	-- 水平速度限幅与 Y 轴忽略（100 studs/s -> 截断到 50 studs/s * 0.14s = 7.0 studs）
	local dx1, dz1, lead1 = HorrorRules.ComputeTargetLeadOffset(Vec3.new(0, 999, -100), 0.16, leadCfg, 1)
	assert(math.abs(lead1 - 0.14) < 1e-6 and math.abs(dx1) < 1e-6 and math.abs(dz1 - (-7.0)) < 1e-4, "Clamps horizontal speed to maxSpeed and ignores Y")
	local dx2, dz2 = HorrorRules.ComputeTargetLeadOffset(Vec3.new(20, 0, 0), 0.16, leadCfg, 0.5)
	assert(math.abs(dx2 - 1.4) < 1e-4 and math.abs(dz2) < 1e-6, "ScaleFactor scales offset proportionally")

	-- 静止玩家在圈内 -> 触发
	assert(HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -3.6), Vec3.new(0, 0, 0), 0.16, 3.2, 3.8, 4.8, leadCfg
	), "Stationary target inside triggerRange triggers")

	-- 玩家当前在圈内(-3.4)，但正以 38 studs/s 高速远离(-Z)，0.14s 后外推到 -8.72 > 3.8 -> 禁止空挥
	assert(not HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -3.4), Vec3.new(0, 0, -38), 0.16, 3.2, 3.8, 4.8, leadCfg
	), "High-speed fleeing target predicted outside triggerRange must not trigger")

	-- 玩家当前在圈外(-4.5)，正以 30 studs/s 高速迎面跑来(+Z)，外推落入 -0.3 圈内 -> 非对称双门控拒绝提前抬手
	assert(not HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -4.5), Vec3.new(0, 0, 30), 0.16, 3.2, 3.8, 4.8, leadCfg
	), "Target currently outside triggerRange approaching fast must not pre-trigger")

	-- 玩家在圈内(-2.0)且中低速移动(10 studs/s -> 外推至 -3.4 <= 3.8) -> 正常触发
	assert(HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -2.0), Vec3.new(0, 0, -10), 0.16, 3.2, 3.8, 4.8, leadCfg
	), "Slow moving target still predicted within triggerRange triggers")

	-- 不同楼层（垂直超差）-> 不触发
	assert(not HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 12.0, -1.0), Vec3.new(0, 0, 0), 0.16, 3.2, 3.8, 4.8, leadCfg
	), "Vertical out of bounds must not trigger")

	-- 前摇前冲配置解析与边界夹紧
	assert(cfgDefault.windupMoveFactor == 0, "windupMoveFactor defaults to 0 when omitted")
	local cfgLunge = HorrorRules.ResolveMonsterAttackConfig(baseA, { AttackWindupMoveFactor = 0.65 })
	assert(math.abs(cfgLunge.windupMoveFactor - 0.65) < 1e-6, "windupMoveFactor parses configured value")
	local cfgLungeNeg = HorrorRules.ResolveMonsterAttackConfig(baseA, { AttackWindupMoveFactor = -0.5 })
	assert(cfgLungeNeg.windupMoveFactor == 0, "negative windupMoveFactor clamps to 0")
	local cfgLungeMax = HorrorRules.ResolveMonsterAttackConfig(baseA, { AttackWindupMoveFactor = 2.5 })
	assert(cfgLungeMax.windupMoveFactor == 1.5, "excessive windupMoveFactor clamps to 1.5")

	-- 带前摇前冲速度补偿的触发门控（防止收紧触发半径后贴身逃跑死锁）
	-- 距 2.5 < trigger 3.2，移速 16 远离，0.14s 外推至 4.74：无前冲会死锁不挥，带 12 studs/s 前冲后 (4.74 - 1.68 = 3.06 <= 3.2) 正常出手
	assert(not HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -2.5), Vec3.new(0, 0, -16), 0.16, 3.2, 3.2, 4.8, leadCfg
	), "Without windup lunge compensation, tight trigger deadlocks fleeing target")
	assert(HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -2.5), Vec3.new(0, 0, -16), 0.16, 3.2, 3.2, 4.8, leadCfg, 12.0
	), "With windup lunge compensation, close fleeing target triggers cleanly")
	-- 圈外高速迎面跑来（-3.6 < -3.2）仍被 Gate 1 拒绝
	assert(not HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -3.6), Vec3.new(0, 0, 30), 0.16, 3.2, 3.2, 4.8, leadCfg, 12.0
	), "Target outside triggerRange approaching fast still must not pre-trigger")
	-- 边缘高速冲刺逃离（-3.1, 移速 38 -> 8.42 - 1.68 = 6.74 > 3.2）仍被 Gate 2 拒绝
	assert(not HorrorRules.IsTargetInPredictedAttackTrigger(
		mPos, Vec3.new(0, 23.2, -3.1), Vec3.new(0, 0, -38), 0.16, 3.2, 3.2, 4.8, leadCfg, 12.0
	), "Fast sprinting target outrunning windup lunge still must not trigger")

	-- 逃跑防隔空受击命中校验（IsTargetInPredictedAttackHit）
	-- 1) 静止目标在命中半径内（-3.2 <= 3.6）-> 命中
	assert(HorrorRules.IsTargetInPredictedAttackHit(
		mPos, mFwd, Vec3.new(0, 23.2, -3.2), Vec3.new(0, 0, 0), 0.12, 0.0, 3.6, 58, 1.5, 4.2, leadCfg, 1.0
	), "Stationary target inside hitRange hits")
	-- 2) 迎面跑来目标在命中半径内（-3.4 <= 3.6，且 predDist < rawDist）-> 命中
	assert(HorrorRules.IsTargetInPredictedAttackHit(
		mPos, mFwd, Vec3.new(0, 23.2, -3.4), Vec3.new(0, 0, 16), 0.12, 0.0, 3.6, 58, 1.5, 4.2, leadCfg, 1.0
	), "Approaching target inside hitRange hits")
	-- 3) 贴身逃跑目标（-1.4，移速 16 远离，0.12s lead -> -1.4 - 1.92 = -3.32 <= 3.6）-> 命中
	assert(HorrorRules.IsTargetInPredictedAttackHit(
		mPos, mFwd, Vec3.new(0, 23.2, -1.4), Vec3.new(0, 0, -16), 0.12, 0.0, 3.6, 58, 1.5, 4.2, leadCfg, 1.0
	), "Close fleeing target predicted still within hitRange hits")
	-- 4) 边缘逃跑目标（-2.4，移速 16 远离，0.12s lead -> -2.4 - 1.92 = -4.32 > 3.6）-> 拒绝隔空受击
	assert(not HorrorRules.IsTargetInPredictedAttackHit(
		mPos, mFwd, Vec3.new(0, 23.2, -2.4), Vec3.new(0, 0, -16), 0.12, 0.0, 3.6, 58, 1.5, 4.2, leadCfg, 1.0
	), "Edge fleeing target predicted outside hitRange must miss")
	-- 5) 背后绕后躲避 / 跨层 -> 拒绝
	assert(not HorrorRules.IsTargetInPredictedAttackHit(
		mPos, mFwd, Vec3.new(0, 23.2, 2.2), Vec3.new(0, 0, 0), 0.12, 0.0, 3.6, 58, 1.5, 4.2, leadCfg, 1.0
	), "Behind beyond closeRadius misses")
	assert(not HorrorRules.IsTargetInPredictedAttackHit(
		mPos, mFwd, Vec3.new(0, 10.0, -1.0), Vec3.new(0, 0, 0), 0.12, 0.0, 3.6, 58, 1.5, 4.2, leadCfg, 1.0
	), "Vertical out of bounds misses")
end

-- 12. 2 倍尸蛋排开半径、方向兜底与表面命中距离计算
do
	local roblox = require("@lune/roblox")
	local Vec3 = roblox.Vector3
	local shellSize = Vec3.new(7.8, 10.1, 7.1)
	local repelRadius = HorrorRules.ComputeEggRepelRadius(shellSize, 1.6, 1.2)
	assert(math.abs(repelRadius - 6.7) < 1e-4, "2.0x egg repel radius must equal 3.9 + 1.6 + 1.2 = 6.7")

	local dRadial = HorrorRules.ResolveEggPushDirection(Vec3.new(10, 3, 2), Vec3.new(6, 0.4, 2), Vec3.new(0, 0, -1))
	assert(math.abs(dRadial.X - 1) < 1e-4 and math.abs(dRadial.Z) < 1e-4 and math.abs(dRadial.Magnitude - 1) < 1e-4, "Radial push direction must point away from egg")

	local dOverlap = HorrorRules.ResolveEggPushDirection(Vec3.new(6, 3, 2), Vec3.new(6, 0.4, 2), Vec3.new(0, 0, -1))
	assert(math.abs(dOverlap.Z - 1) < 1e-4 and math.abs(dOverlap.Magnitude - 1) < 1e-4, "Exact center overlap must push opposite to player facing")

	local dFallback = HorrorRules.ResolveEggPushDirection(Vec3.new(6, 3, 2), Vec3.new(6, 0.4, 2), nil)
	assert(math.abs(dFallback.Magnitude - 1) < 1e-4, "Zero facing fallback must still produce a unit vector")

	local eggCenter = Vec3.new(0, 5.4, 0)
	local surfH, surfV = HorrorRules.ComputeEggSurfaceDistance(Vec3.new(5.2, 3.0, 0), eggCenter, 3.9, 5.05)
	assert(math.abs(surfH - 1.3) < 1e-4 and surfV == 0, "Player next to 2.0x egg shell must have small surface distance")

	local farH, farV = HorrorRules.ComputeEggSurfaceDistance(Vec3.new(16, 3.0, 0), eggCenter, 3.9, 5.05)
	assert(math.abs(farH - 12.1) < 1e-4 and farV == 0, "Distant player surface distance must exceed melee range")

	local upH, upV = HorrorRules.ComputeEggSurfaceDistance(Vec3.new(0, 23.0, 0), eggCenter, 3.9, 6.05)
	assert(upH == 0 and upV > 6.0, "First floor player must stay vertically separated from basement egg")
end

-- 13. 模型空间实例（AttackTriggerRange / AttackHitRange）3D 体积与外推判定
do
	local roblox = require("@lune/roblox")
	local Vec3 = roblox.Vector3
	local CF = roblox.CFrame
	local anchorCF = CF.new(10, 0.2, 10)
	local blockVol = {
		localCFrame = CF.new(0, 3.0, -2.5),
		size = Vec3.new(6.0, 6.0, 7.0),
		shape = "Block",
	}
	assert(HorrorRules.IsPointInAttackVolume(anchorCF, blockVol, Vec3.new(10, 3.1, 6.0)), "Player in front block hit volume must hit")
	assert(HorrorRules.IsPointInAttackVolume(anchorCF, blockVol, Vec3.new(12.5, 3.1, 4.5)), "Player near edge inside block volume must hit")
	assert(not HorrorRules.IsPointInAttackVolume(anchorCF, blockVol, Vec3.new(10, 3.1, 12.0)), "Player behind block volume must miss")
	assert(not HorrorRules.IsPointInAttackVolume(anchorCF, blockVol, Vec3.new(10, 10.0, 6.0)), "Player vertically above block volume must miss")

	local cylVol = {
		localCFrame = CF.new(0, 3.0, 0) * CF.Angles(0, 0, math.pi * 0.5),
		size = Vec3.new(6.0, 8.0, 8.0),
		shape = "Cylinder",
	}
	assert(HorrorRules.IsPointInAttackVolume(anchorCF, cylVol, Vec3.new(13.5, 3.1, 10)), "Point inside upright cylinder trigger radius (4.0) must hit")
	assert(not HorrorRules.IsPointInAttackVolume(anchorCF, cylVol, Vec3.new(13.2, 3.1, 13.2)), "Diagonal corner outside cylinder radius must miss")

	local ballVol = {
		localCFrame = CF.new(0, 3.0, 0),
		size = Vec3.new(6.0, 6.0, 6.0),
		shape = "Ball",
	}
	assert(HorrorRules.IsPointInAttackVolume(anchorCF, ballVol, Vec3.new(10, 3.2, 12.5)), "Point inside sphere radius must hit")
	assert(not HorrorRules.IsPointInAttackVolume(anchorCF, ballVol, Vec3.new(12.5, 5.5, 12.5)), "Corner outside sphere radius must miss")

	local leadCfg = { pingScale = 0.5, baseSeconds = 0.06, minSeconds = 0.06, maxSeconds = 0.22, maxSpeed = 50.0 }
	assert(HorrorRules.IsTargetInPredictedAttackVolumeTrigger(
		anchorCF, cylVol, Vec3.new(10, 3.1, 5.5), Vec3.new(0, 0, 16), 0.12, leadCfg
	), "Target moving toward cylinder trigger volume must trigger via lead")
	assert(not HorrorRules.IsTargetInPredictedAttackVolumeHit(
		anchorCF, blockVol, Vec3.new(10, 3.1, 4.3), Vec3.new(0, 0, -24), 0.20, leadCfg, 1.0
	), "Target fleeing out of block front edge with lead must miss")
end

-- 14. 浓雾危险进度驱动心跳调优、平滑升降与红框渐浓/安全区淡出
do
	local r0, c0 = HorrorRules.ComputeFogTension(0, 50, 0, 1.45)
	assert(r0 == 0 and c0 == 0, "Zero danger must yield zero tension")
	local rSafe, cSafe = HorrorRules.ComputeFogTension(40, 50, 0.2, 1.45)
	assert(rSafe == 0 and cSafe == 0, "Basement safeHideSeconds > 0 must immediately drop tension target to zero")

	local rMid, cMid = HorrorRules.ComputeFogTension(25, 50, 0, 1.45)
	local rMax, cMax = HorrorRules.ComputeFogTension(50, 50, 0, 1.45)
	assert(math.abs(rMid - 0.5) < 1e-6 and cMid > 0 and cMid < rMid, "Mid tension curve must stay positive and below linear ratio")
	assert(rMax == 1 and cMax == 1 and cMax > cMid, "Max danger must reach 1.0 tension")

	local sp0, vol0 = HorrorRules.ComputeFogHeartbeatTuning(0, 0.75, 1.75, 0.25, 1.40)
	assert(sp0 == 0.75 and vol0 == 0, "Zero intensity must mute heartbeat")
	local spLow, volLow = HorrorRules.ComputeFogHeartbeatTuning(0.2, 0.75, 1.75, 0.25, 1.40)
	local spHigh, volHigh = HorrorRules.ComputeFogHeartbeatTuning(0.8, 0.75, 1.75, 0.25, 1.40)
	assert(spLow < spHigh and volLow < volHigh, "Higher intensity must increase heartbeat speed and volume")
	local spMax, volMax = HorrorRules.ComputeFogHeartbeatTuning(1, 0.75, 1.75, 0.25, 1.40)
	assert(math.abs(spMax - 1.75) < 1e-6 and math.abs(volMax - 1.40) < 1e-6)

	local up1 = HorrorRules.StepSmoothIntensity(0, 0.8, 0.1, 0.25, 0.65)
	assert(math.abs(up1 - 0.4) < 1e-6, "Intensity must ramp up smoothly according to fadeInSec")
	local up2 = HorrorRules.StepSmoothIntensity(up1, 0.8, 0.5, 0.25, 0.65)
	assert(math.abs(up2 - 0.8) < 1e-6, "Intensity must clamp at target")
	local down1 = HorrorRules.StepSmoothIntensity(0.8, 0, 0.325, 0.25, 0.65)
	assert(math.abs(down1 - 0.3) < 1e-6, "Intensity must ramp down smoothly according to fadeOutSec")
	local down2 = HorrorRules.StepSmoothIntensity(down1, 0, 0.5, 0.25, 0.65)
	assert(down2 == 0, "Intensity must clamp at zero after fade out")

	local roblox = require("@lune/roblox")
	local Instance = roblox.Instance
	local HudMod = require("./HorrorHudView")
	local gui = Instance.new("ScreenGui")
	local fogBackdrop = Instance.new("ImageLabel")
	fogBackdrop.Name = "FogVignetteBackdrop"
	fogBackdrop.Visible = false
	fogBackdrop.Parent = gui

	local hud = HudMod.View.new(gui)
	for _ = 1, 10 do
		hud:Update(0.1, 100, 1, "Night", 120, {}, { dangerSeconds = 10, safeHideSeconds = 0, stage = "Safe" }, true, nil)
	end
	assert(fogBackdrop.Visible == true, "Danger > 0% must show red vignette even in Safe stage")
	local lowR = fogBackdrop.ImageColor3.R
	local lowAlpha = fogBackdrop.ImageTransparency

	for _ = 1, 10 do
		hud:Update(0.1, 101, 1, "Night", 120, {}, { dangerSeconds = 50, safeHideSeconds = 0, stage = "Chase" }, true, nil)
	end
	assert(fogBackdrop.Visible == true)
	assert(fogBackdrop.ImageColor3.R > lowR, "Higher danger must produce redder ImageColor3.R")
	assert(fogBackdrop.ImageTransparency < lowAlpha, "Higher danger must produce more opaque red vignette")

	-- 进入地下室安全区后应平滑淡出并最终隐藏
	hud:Update(0.2, 102, 1, "Night", 120, {}, { dangerSeconds = 50, safeHideSeconds = 0.2, stage = "Chase" }, true, nil)
	assert(fogBackdrop.Visible == true, "Fading out in basement should stay visible before reaching zero")
	hud:Update(0.6, 102.6, 1, "Night", 120, {}, { dangerSeconds = 50, safeHideSeconds = 0.8, stage = "Chase" }, true, nil)
	assert(fogBackdrop.Visible == false, "Red vignette must hide after fade out in basement safe zone")
end

-- 15. 怪物 A 距离进度、地下室怪物 B/C 召唤孵化与出场 100% 进度联动
do
	assert(HorrorRules.ComputeMonsterADistanceRatio(nil, 60, 10) == 0, "Missing MonsterA must yield 0")
	assert(HorrorRules.ComputeMonsterADistanceRatio(75, 60, 10) == 0, "Distance >= start must yield 0")
	assert(math.abs(HorrorRules.ComputeMonsterADistanceRatio(35, 60, 10) - 0.5) < 1e-6, "Mid distance must yield 0.5")
	assert(HorrorRules.ComputeMonsterADistanceRatio(10, 60, 10) == 1, "Distance <= max must yield 1")
	assert(HorrorRules.ComputeMonsterADistanceRatio(4, 60, 10) == 1, "Closer than max must clamp to 1")

	-- 非地下室仅受怪物 A 距离影响，忽略地下室法阵/蛋/怪物 B/C
	local upRaw0, upCurved0 = HorrorRules.ComputeHorrorTension(false, 80, 60, 10, 0.9, 0.9, true, 1.45)
	assert(upRaw0 == 0 and upCurved0 == 0, "Upstairs must ignore basement ritual/egg/monsters")
	local upRawMid, upCurvedMid = HorrorRules.ComputeHorrorTension(false, 35, 60, 10, 0, 0, false, 1.45)
	assert(math.abs(upRawMid - 0.5) < 1e-6 and upCurvedMid > 0 and upCurvedMid < 0.5)
	local upRawFull, upCurvedFull = HorrorRules.ComputeHorrorTension(false, 8, 60, 10, 0, 0, false, 1.45)
	assert(upRawFull == 1 and upCurvedFull == 1)

	-- 地下室屏蔽怪物 A 距离，按召唤与孵化进度较大值递增，怪物 B/C 出来后保持 100%
	local baseRaw0, baseCurved0 = HorrorRules.ComputeHorrorTension(true, 5, 60, 10, 0, 0, false, 1.45)
	assert(baseRaw0 == 0 and baseCurved0 == 0, "Basement must ignore MonsterA distance")
	local baseRawMix, baseCurvedMix = HorrorRules.ComputeHorrorTension(true, 5, 60, 10, 0.3, 0.7, false, 1.45)
	assert(math.abs(baseRawMix - 0.7) < 1e-6 and baseCurvedMix > 0 and baseCurvedMix < 0.7)
	local baseRawSpawned, baseCurvedSpawned = HorrorRules.ComputeHorrorTension(true, 100, 60, 10, 0, 0, true, 1.45)
	assert(baseRawSpawned == 1 and baseCurvedSpawned == 1, "Active MonsterB/C in basement must lock 100% tension")

	-- HorrorHudView 显式传入 horrorTension 时应按传入紧张度渲染红框并支持归零淡出
	local roblox = require("@lune/roblox")
	local Instance = roblox.Instance
	local HudMod = require("./HorrorHudView")
	local gui = Instance.new("ScreenGui")
	local fogBackdrop = Instance.new("ImageLabel")
	fogBackdrop.Name = "FogVignetteBackdrop"
	fogBackdrop.Visible = false
	fogBackdrop.Parent = gui

	local hud = HudMod.View.new(gui)
	for _ = 1, 10 do
		hud:Update(0.1, 200, 1, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil, false, 0, 0.25)
	end
	assert(fogBackdrop.Visible == true, "horrorTension > 0 must show red vignette even without fogActive")
	local lowR = fogBackdrop.ImageColor3.R
	local lowAlpha = fogBackdrop.ImageTransparency

	for _ = 1, 10 do
		hud:Update(0.1, 201, 1, "Night", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil, false, 0, 1.0)
	end
	assert(fogBackdrop.ImageColor3.R > lowR and fogBackdrop.ImageTransparency < lowAlpha, "horrorTension = 1.0 must produce redder and stronger vignette")

	for _ = 1, 8 do
		hud:Update(0.1, 202, 1, "Night", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil, false, 0, 0)
	end
	assert(fogBackdrop.Visible == false, "horrorTension = 0 must smoothly fade out and hide vignette")
end

-- 16. 楼梯斜坡高度与跨层桥接航点规则
do
	local Vec3 = require("@lune/roblox").Vector3
	local bridge = {
		bottom = Vec3.new(-74.0, 0.4, 11.5),
		top = Vec3.new(-74.3, 20.3, -31.5),
		outside = Vec3.new(-74.3, 20.3, -45.5),
	}
	local allowedIndoor = { BasementSafe = true, Stair = true, FirstFloorDoor = true }

	-- 线性高度插值与楼梯下方误判过滤
	local midY = HorrorRules.ComputeStairSurfaceY(Vec3.new(-74, 0, -10.0), bridge.bottom, bridge.top)
	assert(math.abs(midY - 10.35) < 0.05, "Mid stair surface Y must interpolate between bottom and top")
	assert(HorrorRules.IsPositionOnStairSlope(Vec3.new(-74, 10.5, -10), bridge.bottom, bridge.top, 1.0), "Point on mid stair must be on slope")
	assert(not HorrorRules.IsPositionOnStairSlope(Vec3.new(-74, 3.0, -10), bridge.bottom, bridge.top, 1.0), "Point under stair must NOT be on slope")

	-- 同在楼梯上：直接追向目标，绝不强行插入 bridge.top
	local stairTarget = Vec3.new(-74, 8.0, -5.0)
	local sameStair = HorrorRules.BuildStairBridgeWaypoints("Stair", "Stair", stairTarget, bridge, allowedIndoor)
	assert(sameStair ~= nil and #sameStair == 1 and sameStair[1] == stairTarget, "Stair -> Stair must target player directly without bridge.top")

	-- 地下室上楼梯：只经由 bridge.bottom 到目标，不再去 bridge.top
	local baseToStair = HorrorRules.BuildStairBridgeWaypoints("BasementSafe", "Stair", stairTarget, bridge, allowedIndoor)
	assert(baseToStair ~= nil and #baseToStair == 2 and baseToStair[1] == bridge.bottom and baseToStair[2] == stairTarget, "BasementSafe -> Stair must not route via top")

	-- 一楼下楼梯：只经由 bridge.top 到目标，不绕到 bridge.bottom
	local doorToStair = HorrorRules.BuildStairBridgeWaypoints("FirstFloorDoor", "Stair", stairTarget, bridge, allowedIndoor)
	assert(doorToStair ~= nil and #doorToStair == 2 and doorToStair[1] == bridge.top and doorToStair[2] == stairTarget, "FirstFloorDoor -> Stair must not route via bottom")

	-- 楼梯下到地下室：仅给出 bridge.bottom 出口，交由同层 Pathfinding 绕进楼梯下方
	local underTarget = Vec3.new(-74, 3.0, -12.0)
	local stairToBase = HorrorRules.BuildStairBridgeWaypoints("Stair", "BasementSafe", underTarget, bridge, allowedIndoor)
	assert(stairToBase ~= nil and #stairToBase == 1 and stairToBase[1] == bridge.bottom, "Stair -> BasementSafe must exit at bridge.bottom before basement pathfinding")

	-- 同在地下室：返回 nil 交由同层通视/Pathfinding 处理
	assert(HorrorRules.BuildStairBridgeWaypoints("BasementSafe", "BasementSafe", underTarget, bridge, allowedIndoor) == nil, "Same layer must return nil")
end

-- 17. 生存 7 天黎明横幅：菱形状态、RichText 金色数字、动画时序、7 天达成态、共存与团灭清理
do
	local roblox = require("@lune/roblox")
	local Instance, Color3, UDim2 = roblox.Instance, roblox.Color3, roblox.UDim2
	local HudMod = require("./HorrorHudView")

	local gui = Instance.new("ScreenGui")
	local center = Instance.new("Frame")
	center.Name = "CenterFrame"
	center.Parent = gui

	local alertBanner = Instance.new("ImageLabel")
	alertBanner.Name = "HorrorAlertBanner"
	alertBanner.Visible = false
	alertBanner.Parent = center

	local alertText = Instance.new("TextLabel")
	alertText.Name = "AlertText"
	alertText.Parent = alertBanner
	local alertText = Instance.new("TextLabel")
	alertText.Name = "AlertText"
	alertText.Parent = alertBanner

	local dawnBanner = Instance.new("Frame")
	dawnBanner.Name = "SurvivalDawnBanner"
	dawnBanner.Visible = false
	dawnBanner:SetAttribute("FilledIcon", "filled://icon")
	dawnBanner:SetAttribute("ActiveIcon", "active://icon")
	dawnBanner:SetAttribute("EmptyIcon", "empty://icon")
	dawnBanner.Parent = center

	local backdrop = Instance.new("Frame")
	backdrop.Name = "BackdropFrame"
	backdrop.BackgroundTransparency = 0.22
	backdrop.Parent = dawnBanner

	local sunrise = Instance.new("ImageLabel")
	sunrise.Name = "SunriseIcon"
	sunrise.Parent = dawnBanner

	local goalText = Instance.new("TextLabel")
	goalText.Name = "GoalText"
	goalText.TextSize = 26
	goalText.Parent = dawnBanner
	local goalStroke = Instance.new("UIStroke")
	goalStroke.Parent = goalText

	local dayText = Instance.new("TextLabel")
	dayText.Name = "DayMainText"
	dayText.TextSize = 56
	dayText.Parent = dawnBanner
	local dayStroke = Instance.new("UIStroke")
	dayStroke.Parent = dayText

	local diamondsRow = Instance.new("Frame")
	diamondsRow.Name = "DiamondsRow"
	diamondsRow.Parent = dawnBanner
	local diamonds = {}
	local scales = {}
	for i = 1, 7 do
		local d = Instance.new("ImageLabel")
		d.Name = "Diamond" .. tostring(i)
		d.Parent = diamondsRow
		local sc = Instance.new("UIScale")
		sc.Name = "PulseScale"
		sc.Scale = 1
		sc.Parent = d
		diamonds[i] = d
		scales[i] = sc
	end

	local hud = HudMod.View.new(gui)

	-- 第 1 天：第 1 颗高亮，其余 6 颗空心
	hud:ShowDawnSurvivalBanner(1, false, 4, "DayStartCue")
	assert(dawnBanner.Visible == true, "Dawn banner must show on Day 1")
	assert(diamonds[1].Image == "active://icon" and diamonds[2].Image == "empty://icon" and diamonds[7].Image == "empty://icon", "Day 1 diamond states mismatch")
	assert(string.find(dayText.Text, '<font color="#FFD84D" size="', 1, true) ~= nil and string.find(dayText.Text, ">1</font>", 1, true) ~= nil, "Day 1 main text must highlight 1 in gold")

	-- 第 3 天 + 动画时序：前 2 颗实心，第 3 颗发光，后 4 颗空心；与 HorrorAlertBanner 共存
	hud:ShowAlert("HorrorFogWarn", Color3.fromRGB(255, 195, 85), 3.0)
	hud:ShowDawnSurvivalBanner(3, false, 4, "DayStartCue")
	assert(alertBanner.Visible == true and dawnBanner.Visible == true, "SurvivalDawnBanner must coexist with HorrorAlertBanner")
	assert(diamonds[1].Image == "filled://icon" and diamonds[2].Image == "filled://icon", "Day 3 first 2 diamonds must be filled")
	assert(diamonds[3].Image == "active://icon", "Day 3 diamond 3 must be active")
	assert(diamonds[4].Image == "empty://icon" and diamonds[7].Image == "empty://icon", "Day 3 last 4 diamonds must be empty")
	assert(string.find(dayText.Text, ">3</font>", 1, true) ~= nil, "Day 3 main text must highlight 3 in gold")
	assert(dayText.TextTransparency == 1 and backdrop.BackgroundTransparency == 1, "At t=0 banner must start transparent before fade-in")

	-- 0.2s 淡入中
	hud:Update(0.2, 100, 3, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(dayText.TextTransparency > 0 and dayText.TextTransparency < 1, "At 0.2s banner must be mid fade-in")

	-- 0.65s 当前菱形脉冲放大
	hud:Update(0.45, 101, 3, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(dayText.TextTransparency < 0.01 and scales[3].Scale > 1.12, "At 0.65s banner must be opaque and diamond 3 pulsing")

	-- 1.5s 保持 1.12 高亮
	hud:Update(0.85, 102, 3, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(math.abs(scales[3].Scale - 1.12) < 1e-4, "At 1.5s diamond 3 must hold 1.12 highlight")

	-- 3.8s 淡出中
	hud:Update(2.3, 104, 3, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(dawnBanner.Visible == true and dayText.TextTransparency > 0.1 and dayText.TextTransparency < 1, "At 3.8s banner must be fading out")

	-- 4.1s 自动隐藏
	hud:Update(0.3, 105, 3, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(dawnBanner.Visible == false, "After 4.0s banner must hide automatically")

	-- 第 7 天：前 6 颗实心，第 7 颗发光
	hud:ShowDawnSurvivalBanner(7, false, 4)
	assert(diamonds[6].Image == "filled://icon" and diamonds[7].Image == "active://icon", "Day 7 must fill 1..6 and activate 7")

	-- 第 7 晚后迎来黎明：6 秒达成态，不含 8/7，波纹点亮后全部填满
	hud:ShowDawnSurvivalBanner(7, true, 6)
	assert(string.find(dayText.Text, "8/7", 1, true) == nil, "Completion banner must not show 8/7")
	assert(string.find(dayText.Text, "7 DAYS SURVIVED", 1, true) ~= nil, "Completion banner must show goal complete text")
	for i = 1, 7 do
		assert(diamonds[i].Image == "filled://icon", "Completion banner starts with all 7 diamonds filled")
	end
	hud:Update(0.5, 106, 8, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(diamonds[1].Image == "active://icon" and scales[1].Scale > 1.0, "At 0.5s completion wave must pulse diamond 1")
	hud:Update(1.0, 107, 8, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	for i = 1, 7 do
		assert(diamonds[i].Image == "filled://icon" and math.abs(scales[i].Scale - 1) < 1e-4, "After wave all 7 diamonds settle filled")
	end
	hud:Update(4.0, 111, 8, "Day", 120, {}, { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }, false, nil)
	assert(dawnBanner.Visible == true, "Completion banner must still be visible at 5.5s")

	-- 团灭重置立即隐藏
	hud:ClearTransientAlerts()
	assert(dawnBanner.Visible == false, "ClearTransientAlerts must hide dawn banner immediately")
end

-- 11. 第 7 天祭坛寻魂概率模型
do
	local cfg: HorrorRules.SoulSearchConfig = {
		BaseChance = 0.05,
		StepChance = 0.02,
		MaxChance = 1.0,
	}
	assert(not HorrorRules.IsSoulSearchActive(1), "Day 1 must not activate soul search")
	assert(not HorrorRules.IsSoulSearchActive(6), "Day 6 must not activate soul search")
	assert(HorrorRules.IsSoulSearchActive(7), "Day 7 must activate soul search")
	assert(HorrorRules.IsSoulSearchActive(8), "Day 8 must activate soul search")

	assert(math.abs(HorrorRules.ComputeSoulSearchChance(0, 0.05, 0.02, 1.0) - 0.05) < 1e-6, "0 misses chance must be 0.05")
	assert(math.abs(HorrorRules.ComputeSoulSearchChance(1, 0.05, 0.02, 1.0) - 0.07) < 1e-6, "1 miss chance must be 0.07")
	assert(math.abs(HorrorRules.ComputeSoulSearchChance(100, 0.05, 0.02, 1.0) - 1.0) < 1e-6, "Chance must clamp at MaxChance 1.0")

	local f6, m6, c6 = HorrorRules.RollSoulSearch(6, 0, 0.0, cfg)
	assert(not f6 and m6 == 0 and c6 == 0, "Day 6 roll must not trigger or increment missCount")

	local f7Miss, m7After1, c7First = HorrorRules.RollSoulSearch(7, 0, 0.05, cfg)
	assert(not f7Miss and m7After1 == 1 and math.abs(c7First - 0.05) < 1e-6, "Roll >= 0.05 must miss and increment missCount to 1")

	local f7Hit, m7AfterHit, c7Second = HorrorRules.RollSoulSearch(7, m7After1, 0.06, cfg)
	assert(f7Hit and m7AfterHit == 1 and math.abs(c7Second - 0.07) < 1e-6, "Roll < 0.07 after 1 miss must hit")

	local f7Guarantee, _, c7Cap = HorrorRules.RollSoulSearch(7, 48, 0.999, cfg)
	assert(f7Guarantee and math.abs(c7Cap - 1.0) < 1e-6, "At 100% cap any roll < 1.0 must succeed")
end

-- 12. 尸体变异候选名单过滤（排除活跃手动绘画会话主白膜与批量陪画白膜）
do
	assert(HorrorRules.CollectActivePaintBodyIds(nil, nil) == nil, "Nil centerId must yield nil activePaintIds")
	local activeIds = HorrorRules.CollectActivePaintBodyIds("body_main", { "body_batch_1", "body_batch_2" })
	assert(activeIds ~= nil and activeIds["body_main"] == true, "Active paint center body must be collected")
	assert(activeIds ~= nil and activeIds["body_batch_1"] == true and activeIds["body_batch_2"] == true, "Active paint batch bodies must be collected")

	assert(not HorrorRules.IsBodyEligibleForMutation({
		id = "body_main",
		kind = "Body",
		location = "Table",
		stage = "Painting",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = true,
	}, activeIds), "Active manual painting center body must be excluded from mutation")

	assert(not HorrorRules.IsBodyEligibleForMutation({
		id = "body_batch_1",
		kind = "Body",
		location = "Table",
		stage = "Painting",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = true,
	}, activeIds), "Active manual painting batch body must be excluded from mutation")

	assert(HorrorRules.IsBodyEligibleForMutation({
		id = "body_main",
		kind = "Body",
		location = "Table",
		stage = "Painting",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = true,
	}, nil), "Idle unfinished body left on painting table with no active session must remain eligible")

	assert(HorrorRules.IsBodyEligibleForMutation({
		id = "body_auto_rune",
		kind = "Body",
		location = "AutoRune",
		stage = "Painting",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = true,
	}, activeIds), "Body on AutoRune must remain eligible even when manual painting is active")

	assert(HorrorRules.IsBodyEligibleForMutation({
		id = "body_pool",
		kind = "Body",
		location = "Pool",
		stage = "Unpainted",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = true,
	}, activeIds), "Normal pool body in basement must be eligible")

	assert(not HorrorRules.IsBodyEligibleForMutation({
		id = "body_altar",
		kind = "Body",
		location = "Altar",
		stage = "Painted",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = true,
	}, activeIds), "Body on Altar must be excluded")

	assert(not HorrorRules.IsBodyEligibleForMutation({
		id = "body_mutated",
		kind = "Body",
		location = "Pool",
		stage = "Unpainted",
		mutatedOnce = true,
		hasParent = true,
		inBasementLayer = true,
	}, activeIds), "Already mutated body must be excluded")

	assert(not HorrorRules.IsBodyEligibleForMutation({
		id = "body_street",
		kind = "Body",
		location = "Street",
		stage = "Stunned",
		mutatedOnce = false,
		hasParent = true,
		inBasementLayer = false,
	}, activeIds), "Body outside basement layer must be excluded")
end

-- 城市剩余人口 HUD：一楼显示、地下室/楼梯隐藏、弹窗/画符避让、千分位双色、5 菱形分档与扣减动效
do
	local roblox = require("@lune/roblox")
	local Instance, Color3 = roblox.Instance, roblox.Color3
	local HudMod = require("./HorrorHudView")
	local gui = Instance.new("ScreenGui")
	local center = Instance.new("Frame")
	center.Name = "CenterFrame"
	center.Parent = gui

	local paintFrame = Instance.new("Frame")
	paintFrame.Name = "PaintFrame"
	paintFrame.Visible = false
	paintFrame.Parent = center

	local alertBanner = Instance.new("ImageLabel")
	alertBanner.Name = "HorrorAlertBanner"
	alertBanner.Visible = false
	alertBanner.Parent = center

	local alertText = Instance.new("TextLabel")
	alertText.Name = "AlertText"
	alertText.Parent = alertBanner

	local dawnBanner = Instance.new("Frame")
	dawnBanner.Name = "SurvivalDawnBanner"
	dawnBanner.Visible = false
	dawnBanner.Parent = center

	local cityPopFrame = Instance.new("Frame")
	cityPopFrame.Name = "CityPopulationFrame"
	cityPopFrame.BackgroundTransparency = 1
	cityPopFrame.Visible = false
	cityPopFrame:SetAttribute("NormalValueColor", Color3.fromRGB(255, 214, 92))
	cityPopFrame:SetAttribute("MaxValueColor", Color3.fromRGB(246, 248, 252))
	cityPopFrame:SetAttribute("DecreaseFlashColor", Color3.fromRGB(255, 118, 128))
	cityPopFrame:SetAttribute("FilledIcon", "pop://filled")
	cityPopFrame:SetAttribute("EmptyIcon", "pop://empty")
	cityPopFrame.Parent = center

	local popScale = Instance.new("UIScale")
	popScale.Name = "PopScale"
	popScale.Scale = 1
	popScale.Parent = cityPopFrame

	local backdropImage = Instance.new("ImageLabel")
	backdropImage.Name = "BackdropImage"
	backdropImage.ImageTransparency = 0.12
	backdropImage.Parent = cityPopFrame

	local peopleIcon = Instance.new("ImageLabel")
	peopleIcon.Name = "PeopleIcon"
	peopleIcon.Parent = cityPopFrame

	local popLines = {}
	for _, lineName in { "TopLeftLine", "TopRightLine", "BottomLeftLine", "BottomRightLine" } do
		local line = Instance.new("Frame")
		line.Name = lineName
		line.BackgroundTransparency = 0.15
		line.Parent = cityPopFrame
		popLines[lineName] = line
	end

	local popDotStrokes = {}
	for _, dotName in { "TopLeftDot", "TopRightDot" } do
		local dot = Instance.new("Frame")
		dot.Name = dotName
		dot.Parent = cityPopFrame
		local dotStroke = Instance.new("UIStroke")
		dotStroke.Transparency = 0.1
		dotStroke.Parent = dot
		popDotStrokes[dotName] = dotStroke
	end

	local popText = Instance.new("TextLabel")
	popText.Name = "PopulationText"
	popText.TextSize = 52
	popText.Parent = cityPopFrame

	local popStroke = Instance.new("UIStroke")
	popStroke.Transparency = 0.08
	popStroke.Parent = popText

	local diamondsRow = Instance.new("Frame")
	diamondsRow.Name = "DiamondsRow"
	diamondsRow.Parent = cityPopFrame
	local popDiamonds = {}
	local popDiamondScales = {}
	for i = 1, 5 do
		local d = Instance.new("ImageLabel")
		d.Name = "Diamond" .. tostring(i)
		d.Parent = diamondsRow
		local sc = Instance.new("UIScale")
		sc.Name = "PulseScale"
		sc.Scale = 1
		sc.Parent = d
		popDiamonds[i] = d
		popDiamondScales[i] = sc
	end

	local hud = HudMod.View.new(gui)
	local safeFog = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }

	-- 地下室不显示，但数据已绑定千分位双色 RichText 与 5 颗实心菱形
	hud:Update(0.5, 100, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, false, 10000, 10000)
	assert(cityPopFrame.Visible == false, "CityPopulationFrame must stay hidden in basement/stair")
	assert(popText.Text == '<font color="#FFD65C">10,000</font> / 10,000', "CityPopulation text must format 10,000 / 10,000 in gold+white")
	assert(popText.TextTransparency == 1 and backdropImage.ImageTransparency == 1 and peopleIcon.ImageTransparency == 1, "Hidden CityPopulation elements must stay transparent")
	for i = 1, 5 do
		assert(popDiamonds[i].Image == "pop://filled", "10000/10000 must light all 5 diamonds")
	end

	-- 上一楼淡入常驻显示
	hud:Update(0.5, 101, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 10000, 10000)
	assert(cityPopFrame.Visible == true and popText.TextTransparency < 0.05 and peopleIcon.ImageTransparency < 0.05, "CityPopulationFrame must fade in on first floor")
	assert(backdropImage.ImageTransparency < 0.20 and popLines["TopLeftLine"].BackgroundTransparency < 0.25 and popDotStrokes["TopLeftDot"].Transparency < 0.20, "Backdrop and decor lines must fade in")

	-- 人口减少触发千分位更新、扣减弹跳与仅当前值闪红（/ 10,000 维持白色）
	hud:Update(0.05, 102, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 9999, 10000)
	assert(string.find(popText.Text, ">9,999</font> / 10,000", 1, true) ~= nil, "CityPopulation text must format 9,999 / 10,000")
	assert(popText.TextColor3 == Color3.fromRGB(246, 248, 252), "Max denominator color must remain white during flash")
	assert(string.find(popText.Text, 'color="#FFD65C"', 1, true) == nil, "Current value must shift away from normal gold during flash")
	assert(popScale.Scale > 1, "PopScale must bounce on population decrease")

	-- 跨 20% 档位（8000 -> 4 颗亮、第 5 颗熄灭并触发缩放脉冲）
	hud:Update(0.05, 102.5, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 8000, 10000)
	assert(popDiamonds[4].Image == "pop://filled" and popDiamonds[5].Image == "pop://empty", "8000/10000 must light 4 diamonds and empty 5th")
	assert(popDiamondScales[5].Scale > 1 and math.abs(popDiamondScales[4].Scale - 1) < 1e-4, "Extinguished 5th diamond must pulse")

	-- 顶部警报与画符面板出现时自动避让隐藏
	hud:ShowAlert("HorrorFogWarn", Color3.fromRGB(255, 195, 85), 5.0)
	hud:Update(0.5, 103, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 8000, 10000)
	assert(cityPopFrame.Visible == false, "CityPopulationFrame must hide while alertBanner is visible")
	hud:ClearTransientAlerts()
	hud:Update(0.5, 103.5, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 8000, 10000)
	assert(cityPopFrame.Visible == true, "CityPopulationFrame must show again after alert clears")

	paintFrame.Visible = true
	hud:Update(0.5, 104, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 8000, 10000)
	assert(cityPopFrame.Visible == false, "CityPopulationFrame must hide while paintFrame is visible")
	paintFrame.Visible = false

	-- 回到一楼恢复（5665 -> 3 颗亮，闪红结束后恢复纯金色），0 人口全灭，回到地下室淡出
	hud:Update(0.5, 105, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 5665, 10000)
	assert(cityPopFrame.Visible == true and popText.Text == '<font color="#FFD65C">5,665</font> / 10,000', "CityPopulationFrame must resume 5,665 / 10,000 on first floor")
	assert(popDiamonds[3].Image == "pop://filled" and popDiamonds[4].Image == "pop://empty", "5665/10000 must light 3 diamonds")

	hud:Update(0.5, 105.5, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, true, 0, 10000)
	for i = 1, 5 do
		assert(popDiamonds[i].Image == "pop://empty", "0/10000 must empty all 5 diamonds")
	end

	hud:Update(0.5, 106, 1, "Day", 520, {}, safeFog, false, nil, false, 0, 0, nil, false, 0, 10000)
	assert(cityPopFrame.Visible == false, "CityPopulationFrame must hide when returning to basement/stair")
end

-- 15. 整合后的中上方常驻危机进度条：5 类事件槽位、进度填充、数值角标、画符避让、DawnBlocked 联动及清理
do
	local roblox = require("@lune/roblox")
	local Instance, Color3, UDim2 = roblox.Instance, roblox.Color3, roblox.UDim2
	local HudMod = require("./HorrorHudView")

	local gui = Instance.new("ScreenGui")
	local center = Instance.new("Frame")
	center.Name = "CenterFrame"
	center.Parent = gui

	local topFrame = Instance.new("ImageLabel")
	topFrame.Name = "DayNightTopFrame"
	topFrame.Parent = center
	local blockedBanner = Instance.new("Frame")
	blockedBanner.Name = "BlockedBannerFrame"
	blockedBanner.Visible = false
	blockedBanner.Parent = topFrame

	local paintFrame = Instance.new("Frame")
	paintFrame.Name = "PaintFrame"
	paintFrame.Visible = false
	paintFrame.Parent = center

	local alertBanner = Instance.new("ImageLabel")
	alertBanner.Name = "HorrorAlertBanner"
	alertBanner.Position = UDim2.fromOffset(960, 28)
	alertBanner.Visible = false
	alertBanner:SetAttribute("DefaultY", 28)
	alertBanner:SetAttribute("PaintAvoidY", 118)
	alertBanner.Parent = center
	local alertText = Instance.new("TextLabel")
	alertText.Name = "AlertText"
	alertText.Parent = alertBanner

	local persistent = Instance.new("Frame")
	persistent.Name = "HorrorPersistentAlerts"
	persistent.Visible = true
	persistent:SetAttribute("WallRitualIcon", "icon://wall")
	persistent:SetAttribute("MonsterBIcon", "icon://monsterb")
	persistent:SetAttribute("MutatingCorpseIcon", "icon://mutating")
	persistent:SetAttribute("MonsterEggIcon", "icon://egg")
	persistent:SetAttribute("MonsterCIcon", "icon://monsterc")
	persistent.Parent = center

	local function makeRow(name)
		local row = Instance.new("Frame")
		row.Name = name
		row.Visible = true
		row.Parent = persistent
		local card = Instance.new("Frame")
		card.Name = "CardFrame"
		card.Position = UDim2.fromScale(0.5, 0.5)
		card.Parent = row
		local cardScale = Instance.new("UIScale")
		cardScale.Name = "CardScale"
		cardScale.Scale = 1
		cardScale.Parent = card
		local stroke = Instance.new("UIStroke")
		stroke.Name = "RowStroke"
		stroke.Parent = card
		local track = Instance.new("Frame")
		track.Name = "BarTrack"
		track.Parent = card
		local fill = Instance.new("Frame")
		fill.Name = "EventBarFill"
		fill.Size = UDim2.fromScale(0.5, 1)
		fill.Parent = track
		local flash = Instance.new("Frame")
		flash.Name = "DangerFlashOverlay"
		flash.BackgroundTransparency = 0.9
		flash.Parent = track
		local sweep = Instance.new("Frame")
		sweep.Name = "SweepOverlay"
		sweep.Visible = false
		sweep.Parent = track
		local icon = Instance.new("ImageLabel")
		icon.Name = "EventIcon"
		icon.Image = ""
		icon.Rotation = 0
		icon.Parent = card
		local label = Instance.new("TextLabel")
		label.Name = "AlertText"
		label.Size = UDim2.fromOffset(486, 54)
		label.Parent = card
		local val = Instance.new("TextLabel")
		val.Name = "ValueText"
		val.TextSize = 32
		val.Parent = card
		return { row = row, card = card, scale = cardScale, stroke = stroke, fill = fill, flash = flash, sweep = sweep, icon = icon, label = label, val = val }
	end

	local r1 = makeRow("EventRow1")
	local r2 = makeRow("EventRow2")

	local hud = HudMod.View.new(gui)
	local safeFog = { dangerSeconds = 0, safeHideSeconds = 0, stage = "Safe" }

	assert(persistent.Visible == false and r1.row.Visible == false and r2.row.Visible == false, "Persistent events must start hidden")
	assert(r1.fill.Size == UDim2.fromScale(0, 1) and r2.fill.Size == UDim2.fromScale(0, 1), "Bar fills must reset to 0 on init")

	-- 单法阵事件：进度条宽度、数值角标、图标与 DawnBlocked 抑制 BlockedBannerFrame + 危急动效激活
	hud:Update(0.1, 100, 1, "DawnBlocked", 200, { "WallRitual" }, safeFog, false, nil, false, 0, 0, {
		{ kind = "WallRitual", ratio = 0.65, valueText = "65%", urgent = false },
	}, false, 10000, 10000)
	assert(persistent.Visible == true and r1.row.Visible == true and r2.row.Visible == false, "Only EventRow1 must show for single WallRitual")
	assert(r1.icon.Image == "icon://wall", "WallRitual icon must bind")
	assert(math.abs(r1.fill.Size.X.Scale - 0.65) < 1e-4, "WallRitual fill ratio must be 0.65")
	assert(r1.val.Visible == true and r1.val.Text == "65%", "WallRitual value badge must show 65%")
	assert(blockedBanner.Visible == false, "BlockedBannerFrame must stay hidden when persistent event row is visible")
	assert(r1.scale.Scale >= 1 and r1.flash.BackgroundTransparency < 0.95, "High danger visuals must activate on DawnBlocked")
	assert(r1.card.Position ~= UDim2.fromScale(0.5, 0.5) and r1.icon.Rotation ~= 0, "Shake and icon tilt must activate on DawnBlocked")

	-- 无常驻事件且处于 DawnBlocked 时兜底显示 BlockedBannerFrame
	hud:Update(0.1, 101, 1, "DawnBlocked", 200, { "WallRitual" }, safeFog, false, nil, false, 0, 0, {}, false, 10000, 10000)
	assert(persistent.Visible == false and blockedBanner.Visible == true, "BlockedBannerFrame must fall back when no persistent row is visible")
	assert(r1.scale.Scale == 1 and r1.card.Position == UDim2.fromScale(0.5, 0.5) and r1.icon.Rotation == 0, "Hidden row must reset transforms")

	-- 双事件同时堆叠（MonsterB + MonsterEgg）与画符态临时横幅避让
	paintFrame.Visible = true
	hud:ShowAlert("HorrorFogWarn", Color3.fromRGB(255, 195, 85), 5.0)
	hud:Update(0.1, 102, 1, "Night", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "MonsterB", ratio = 0.80, valueText = "80%", urgent = true },
		{ kind = "MonsterEgg", ratio = 0.40, valueText = "12s", urgent = false },
	}, false, 10000, 10000)
	assert(persistent.Visible == true and r1.row.Visible == true and r2.row.Visible == true, "Both slots must show when two events are active")
	assert(r1.icon.Image == "icon://monsterb" and r1.val.Text == "80%", "Slot 1 must show MonsterB 80%")
	assert(r2.icon.Image == "icon://egg" and r2.val.Text == "12s", "Slot 2 must show MonsterEgg 12s")
	assert(alertBanner.Position == UDim2.fromOffset(960, 282), "Alert banner must avoid below 2 rows while painting")

	-- 无数值变异态隐藏 ValueText 并展宽 AlertText；画符态 1 行避让到 204
	hud:Update(0.1, 103, 1, "Night", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "MutatingCorpse", ratio = 1, urgent = true, mutatingPhase = "Escaping" },
	}, false, 10000, 10000)
	assert(r1.icon.Image == "icon://mutating" and r1.val.Visible == false, "Mutating without value must hide ValueText")
	assert(r1.label.Size == UDim2.fromOffset(588, 54), "AlertText must widen to 588px when ValueText is hidden")
	assert(alertBanner.Position == UDim2.fromOffset(960, 204), "Alert banner must avoid below 1 row while painting")

	-- 切回 MonsterC 恢复 ValueText 与 486px 宽度
	hud:Update(0.1, 104, 1, "Night", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "MonsterC", ratio = 0.50, valueText = "50%", urgent = true },
	}, false, 10000, 10000)
	assert(r1.icon.Image == "icon://monsterc" and r1.val.Visible == true and r1.val.Text == "50%", "MonsterC must show icon and 50%")
	assert(r1.label.Size == UDim2.fromOffset(486, 54), "AlertText must return to 486px when ValueText is visible")

	-- 无常驻条时恢复 PaintAvoidY=118；非画符态恢复 DefaultY=28
	hud:Update(0.1, 105, 1, "Night", 200, {}, safeFog, false, nil, false, 0, 0, {}, false, 10000, 10000)
	assert(persistent.Visible == false and alertBanner.Position == UDim2.fromOffset(960, 118), "Alert banner must fall back to PaintAvoidY when no event is active")
	paintFrame.Visible = false
	hud:Update(0.1, 106, 1, "Night", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "WallRitual", ratio = 0.30, valueText = "30%", urgent = false },
	}, false, 10000, 10000)
	assert(alertBanner.Position == UDim2.fromOffset(960, 28), "Alert banner must stay at DefaultY when not painting")

	-- 结算 / 全灭重置 / ClearTransientAlerts 统一隐藏并归零进度条与动效
	hud:Update(0.1, 107, 1, "Settling", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "WallRitual", ratio = 0.50, valueText = "50%", urgent = false },
	}, false, 10000, 10000)
	assert(persistent.Visible == false and r1.row.Visible == false, "Persistent events must hide in Settling phase")
	hud:Update(0.1, 108, 1, "WipeResetting", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "WallRitual", ratio = 0.50, valueText = "50%", urgent = false },
	}, false, 10000, 10000)
	assert(persistent.Visible == false and r1.row.Visible == false, "Persistent events must hide in WipeResetting phase")
	hud:Update(0.1, 109, 1, "Night", 200, {}, safeFog, false, nil, false, 0, 0, {
		{ kind = "WallRitual", ratio = 0.50, valueText = "50%", urgent = true },
	}, false, 10000, 10000)
	assert(persistent.Visible == true, "Persistent events must show again in Night phase")
	hud:ClearTransientAlerts()
	assert(persistent.Visible == false and r1.row.Visible == false and r1.fill.Size == UDim2.fromScale(0, 1), "ClearTransientAlerts must hide and reset bars")
	assert(r1.scale.Scale == 1 and r1.card.Position == UDim2.fromScale(0.5, 0.5) and r1.icon.Rotation == 0 and r1.flash.BackgroundTransparency == 1 and r1.sweep.Visible == false, "ClearTransientAlerts must reset all danger animations")
end

print("PASS: Horror rules unit suite")
