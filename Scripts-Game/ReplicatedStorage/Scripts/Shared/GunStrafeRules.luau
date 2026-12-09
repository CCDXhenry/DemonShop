-- 持枪扫射上下半身分离目标偏航角与平滑步进纯规则
--!strict
local GunStrafeRules = {}

export type StrafeConfig = {
	maxYawDegrees: number,
	enterReverseDegrees: number,
	exitReverseDegrees: number,
	turnRate: number,
	returnRate: number,
}

export type StrafeTarget = {
	targetYaw: number,
	isReversing: boolean,
}

local DirectionEpsilon = 0.0001
local YawSnapEpsilon = 0.0001

function GunStrafeRules.ComputeTarget(
	aimDir: Vector3,
	moveDir: Vector3,
	wasReversing: boolean,
	grounded: boolean,
	moving: boolean,
	cfg: StrafeConfig
): StrafeTarget
	if not grounded or not moving then
		return { targetYaw = 0, isReversing = false }
	end

	local flatAim = Vector3.new(aimDir.X, 0, aimDir.Z)
	local flatMove = Vector3.new(moveDir.X, 0, moveDir.Z)
	if flatAim.Magnitude < DirectionEpsilon or flatMove.Magnitude < DirectionEpsilon then
		return { targetYaw = 0, isReversing = false }
	end

	local aimUnit = flatAim.Unit
	local moveUnit = flatMove.Unit
	local forward = aimUnit:Dot(moveUnit)
	local right = aimUnit:Cross(Vector3.yAxis):Dot(moveUnit)
	local rawYaw = math.atan2(-right, forward)
	local absYaw = math.abs(rawYaw)

	local enterRad = math.rad(cfg.enterReverseDegrees)
	local exitRad = math.rad(cfg.exitReverseDegrees)
	local isReversing = if wasReversing then absYaw >= exitRad else absYaw > enterRad

	local desiredYaw = if isReversing then math.atan2(right, -forward) else rawYaw
	local maxRad = math.rad(cfg.maxYawDegrees)
	local targetYaw = math.clamp(desiredYaw, -maxRad, maxRad)

	return {
		targetYaw = targetYaw,
		isReversing = isReversing,
	}
end

function GunStrafeRules.StepYaw(currentYaw: number, targetYaw: number, dt: number, rate: number): number
	local safeDt = math.clamp(dt, 0, 0.1)
	local alpha = 1 - math.exp(-math.max(0, rate) * safeDt)
	local nextYaw = currentYaw + (targetYaw - currentYaw) * alpha
	if targetYaw == 0 and math.abs(nextYaw) < YawSnapEpsilon then
		return 0
	end
	return nextYaw
end

return GunStrafeRules
