-- 持枪扫射上下半身分离目标偏航角与平滑步进规则回归
--!strict
local R = require('@lune/roblox')
local Vector3 = R.Vector3
local Config = require('./GameConfig')
local GunStrafeRules = require('./GunStrafeRules')

local checks = 0
local function check(cond: boolean, msg: string)
	assert(cond, msg)
	checks += 1
end

local function approx(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 0.001)
end

local cfg = Config.Combat.Strafe
check(type(cfg) == 'table', 'GameConfig.Combat.Strafe exists')
check(cfg.maxYawDegrees == 75 and cfg.enterReverseDegrees == 105 and cfg.exitReverseDegrees == 80, 'default strafe angle thresholds match')

local aimForward = Vector3.new(0, 0, -1)

-- 1. 正前移动
do
	local res = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(0, 0, -1), false, true, true, cfg)
	check(approx(res.targetYaw, 0) and not res.isReversing, 'forward move yields zero yaw and no reverse')
end

-- 2. 正左 / 正右横移（受 maxYawDegrees = 75 限幅）
do
	local leftRes = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(-1, 0, 0), false, true, true, cfg)
	check(approx(leftRes.targetYaw, math.rad(75)) and not leftRes.isReversing, 'left strafe clamps to +75 deg')

	local rightRes = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(1, 0, 0), false, true, true, cfg)
	check(approx(rightRes.targetYaw, math.rad(-75)) and not rightRes.isReversing, 'right strafe clamps to -75 deg')
end

-- 3. 正后退
do
	local res = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(0, 0, 1), false, true, true, cfg)
	check(approx(res.targetYaw, 0) and res.isReversing, 'backward move enters reverse with zero yaw')
end

-- 4. 左后 45° / 右后 45°
do
	local backLeft = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(-1, 0, 1), false, true, true, cfg)
	check(backLeft.isReversing and approx(backLeft.targetYaw, math.rad(-45)), 'back-left 45 deg yields -45 deg reverse yaw')

	local backRight = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(1, 0, 1), false, true, true, cfg)
	check(backRight.isReversing and approx(backRight.targetYaw, math.rad(45)), 'back-right 45 deg yields +45 deg reverse yaw')
end

-- 5. 滞回区（95° 与 75°）
do
	local rad95 = math.rad(95)
	local dirLeft95 = Vector3.new(-math.sin(rad95), 0, -math.cos(rad95))

	local fromForward = GunStrafeRules.ComputeTarget(aimForward, dirLeft95, false, true, true, cfg)
	check(not fromForward.isReversing and approx(fromForward.targetYaw, math.rad(75)), '95 deg from forward stays non-reverse')

	local fromReverse = GunStrafeRules.ComputeTarget(aimForward, dirLeft95, true, true, true, cfg)
	check(fromReverse.isReversing and approx(fromReverse.targetYaw, math.rad(-75)), '95 deg from reverse stays reverse')

	local rad75 = math.rad(75)
	local dirLeft75 = Vector3.new(-math.sin(rad75), 0, -math.cos(rad75))
	local exitReverse = GunStrafeRules.ComputeTarget(aimForward, dirLeft75, true, true, true, cfg)
	check(not exitReverse.isReversing and approx(exitReverse.targetYaw, math.rad(75)), '75 deg exits reverse')
end

-- 6. 停步与空中均返回零偏转且退出倒退
do
	local stopped = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(0, 0, 1), true, true, false, cfg)
	check(approx(stopped.targetYaw, 0) and not stopped.isReversing, 'not moving resets targetYaw and reverse')

	local airborne = GunStrafeRules.ComputeTarget(aimForward, Vector3.new(-1, 0, 0), true, false, true, cfg)
	check(approx(airborne.targetYaw, 0) and not airborne.isReversing, 'not grounded resets targetYaw and reverse')
end

-- 7. StepYaw 指数平滑收敛与回正归零
do
	local yaw = 0
	local target = math.rad(75)
	for _ = 1, 10 do
		yaw = GunStrafeRules.StepYaw(yaw, target, 1 / 60, cfg.turnRate)
	end
	check(yaw > math.rad(65) and yaw < target, 'StepYaw converges rapidly toward target')

	for _ = 1, 120 do
		yaw = GunStrafeRules.StepYaw(yaw, 0, 1 / 60, cfg.returnRate)
	end
	check(yaw == 0, 'StepYaw snaps cleanly to 0 when returning')
end

print(string.format('PASS: GunStrafeRules (%d checks)', checks))
