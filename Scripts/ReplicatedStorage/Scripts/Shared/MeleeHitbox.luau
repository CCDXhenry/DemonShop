-- 玩家与自动打手共用的木棍挥击距离、高度与扇形判定
--!strict
local Config = require(script.Parent.GameConfig)

local MeleeHitbox = {}

function MeleeHitbox.GetReachDistance(delta: Vector3, range: number): number?
	local distance = Vector3.new(delta.X, 0, delta.Z).Magnitude
	if distance <= range and math.abs(delta.Y) <= Config.Combat.Melee.HitboxHeight then
		return distance
	end
	return nil
end

function MeleeHitbox.GetTargetDistance(pose: CFrame, target: Vector3, range: number): number?
	local delta = target - pose.Position
	local distance = MeleeHitbox.GetReachDistance(delta, range)
	if distance == nil or distance <= Config.Combat.Melee.CloseHitRadius then
		return distance
	end
	local look = pose.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local facing = if flatLook.Magnitude > 0.001 then flatLook.Unit else -Vector3.zAxis
	local direction = Vector3.new(delta.X, 0, delta.Z).Unit
	return if direction:Dot(facing) >= Config.Combat.Melee.SwingConeDot then distance else nil
end

return MeleeHitbox
