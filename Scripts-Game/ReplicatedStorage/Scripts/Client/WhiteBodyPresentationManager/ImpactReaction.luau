-- 参考 HitReact_Stagger 四拍失衡节奏与重心下沉，将 360° 冲击映射为全身动态受击表现。
--!strict
local Physics = require(script.Parent.Parent.Parent.Shared.PhysicsConfig)
local GameConfig = require(script.Parent.Parent.Parent.Shared.GameConfig)
local Adapter = require(script.Parent.JointAdapter)
local Spring = require(script.Parent.Spring)
local Impact = {}
type Easing = (number) -> number
type Keypoint = { t: number, v: number, ease: Easing }
type Pulse = {
	age: number, started: number, gain: number, fade: number,
	final: boolean, rejected: boolean, confirmed: boolean, superseded: boolean,
	sawHold: boolean, releasing: boolean, releaseAge: number,
	point: Vector3, dir: Vector3, desiredDir: Vector3, twistSign: number, desiredTwistSign: number,
	legHalf: number,
}
export type State = { [string]: Pulse }

local FollowThroughTime = 0.125
local PredictionHoldGrace = 0.25
local DefaultHoldEnd = 0.80
local ReleaseSeconds = 0.18
local HybridBlendOutSeconds = 0.225
local MaxPulseAge = 2.0

local function Linear(u: number): number
	return u
end

local function QuadOut(u: number): number
	return 1 - (1 - u) ^ 2
end

local function CubicOut(u: number): number
	return 1 - (1 - u) ^ 3
end

local BendCurve: { Keypoint } = {
	{ t = 0.000, v = 0.00, ease = Linear },
	{ t = 0.055, v = 1.00, ease = QuadOut },
	{ t = 0.125, v = 0.86, ease = Linear },
}

local TwistCurve: { Keypoint } = {
	{ t = 0.000, v = 0.00, ease = Linear },
	{ t = 0.055, v = 0.68, ease = QuadOut },
	{ t = 0.125, v = 0.95, ease = Linear },
}

local HeadCurve: { Keypoint } = {
	{ t = 0.000, v = 0.00, ease = Linear },
	{ t = 0.055, v = 1.00, ease = QuadOut },
	{ t = 0.125, v = 0.62, ease = Linear },
}

local ArmCurve: { Keypoint } = {
	{ t = 0.000, v = 0.00, ease = Linear },
	{ t = 0.042, v = 0.00, ease = Linear },
	{ t = 0.055, v = 0.42, ease = QuadOut },
	{ t = 0.125, v = 0.92, ease = QuadOut },
}

local DistalCurve: { Keypoint } = {
	{ t = 0.000, v = 0.00, ease = Linear },
	{ t = 0.050, v = 0.00, ease = Linear },
	{ t = 0.125, v = 0.85, ease = QuadOut },
}

local CrouchCurve: { Keypoint } = {
	{ t = 0.000, v = 0.00, ease = Linear },
	{ t = 0.055, v = 0.50, ease = QuadOut },
	{ t = 0.125, v = 1.00, ease = QuadOut },
}

local function SampleCurve(t: number, keys: { Keypoint }): number
	if t <= keys[1].t then
		return keys[1].v
	end
	local count = #keys
	if t >= keys[count].t then
		return keys[count].v
	end
	for i = 2, count do
		local prev = keys[i - 1]
		local curr = keys[i]
		if t <= curr.t then
			local span = curr.t - prev.t
			if span <= 1e-6 then
				return curr.v
			end
			local u = math.clamp((t - prev.t) / span, 0, 1)
			return prev.v + (curr.v - prev.v) * curr.ease(u)
		end
	end
	return keys[count].v
end

local function ComputeTwistSign(point: Vector3, dir: Vector3, hits: number): number
	local flatPoint = Vector3.new(point.X, 0, point.Z)
	local lever = flatPoint:Cross(dir).Y
	local rawTwist = lever * 0.85 - dir.X * 0.45
	if math.abs(rawTwist) < 0.45 then
		local sign = if rawTwist ~= 0 then math.sign(rawTwist) else (if hits % 2 == 1 then -1 else 1)
		rawTwist = sign * 0.45
	end
	return math.clamp(rawTwist, -1, 1)
end

local function ComputeLegHalf(joints: Adapter.Map): number
	local knee = joints.LeftKnee or joints.RightKnee
	local ankle = joints.LeftAnkle or joints.RightAnkle
	if knee and ankle then
		local halfLen = (knee.c0.Position.Magnitude + ankle.c0.Position.Magnitude) * 0.5
		return math.clamp(halfLen, 0.55, 1.2)
	end
	return 0.78
end

local function AddRotation(rotations: { [string]: Vector3 }, name: string, value: Vector3): ()
	rotations[name] = (rotations[name] or Vector3.zero) + value
end

function Impact.Input(state: State, key: string, joints: Adapter.Map, frame: CFrame, position: Vector3,
	direction: Vector3, hits: number, started: number, confirmed: boolean, allowNew: boolean, cfg: Physics.Presentation)
	local _ = cfg
	local pulse = state[key]
	if not pulse and not allowNew then
		return
	end
	local point = frame:PointToObjectSpace(position)
	local localDir = frame:VectorToObjectSpace(direction)
	local flatDir = Vector3.new(localDir.X, 0, localDir.Z)
	local dir = if flatDir.Magnitude > 1e-4 then Spring.Limit(flatDir.Unit, 1) else Vector3.zAxis
	local twistSign = ComputeTwistSign(point, dir, hits)
	local isFinal = hits >= GameConfig.Npc.Street.StunHits

	if pulse then
		if confirmed and not pulse.confirmed then
			pulse.confirmed, pulse.rejected = true, false
			pulse.desiredDir, pulse.desiredTwistSign, pulse.point = dir, twistSign, point
			pulse.final = isFinal
		end
		return
	end

	for otherKey, other in state do
		if otherKey ~= key and not other.rejected and (confirmed or started > other.started) then
			other.superseded = true
		end
	end

	state[key] = {
		age = 0,
		started = started,
		gain = 1,
		fade = 1,
		final = isFinal,
		rejected = false,
		confirmed = confirmed,
		superseded = false,
		sawHold = false,
		releasing = false,
		releaseAge = 0,
		point = point,
		dir = dir,
		desiredDir = dir,
		twistSign = twistSign,
		desiredTwistSign = twistSign,
		legHalf = ComputeLegHalf(joints),
	}
end

function Impact.Reject(state: State, key: string)
	local pulse = state[key]
	if pulse and not pulse.confirmed then
		pulse.rejected = true
	end
end

function Impact.Step(state: State, now: number, cfg: Physics.Presentation, holding: boolean?, useStaggerAnim: boolean?): ({ [string]: Vector3 }, Vector3)
	local rotations: { [string]: Vector3 } = {}
	local translation = Vector3.zero
	local activeReleaseSeconds = if useStaggerAnim then HybridBlendOutSeconds else ReleaseSeconds
	for key, pulse in state do
		local age = math.max(pulse.age, now - pulse.started)
		local dt = age - pulse.age
		local blend = 1 - math.exp(-24 * dt)
		local lerpedDir = pulse.dir:Lerp(pulse.desiredDir, blend)
		pulse.dir = if lerpedDir.Magnitude > 1e-4 then lerpedDir.Unit else pulse.desiredDir
		pulse.twistSign = pulse.twistSign + (pulse.desiredTwistSign - pulse.twistSign) * blend
		if pulse.rejected then
			pulse.gain *= math.exp(-28 * dt)
		end
		if pulse.superseded then
			pulse.fade *= math.exp(-38 * dt)
		end
		pulse.age = age

		if holding == true then
			pulse.sawHold = true
		end

		local releaseStep = dt
		if not pulse.releasing then
			if pulse.final then
				if age >= FollowThroughTime + cfg.Fall.HoldSeconds then
					pulse.releasing = true
					releaseStep = math.min(dt, math.max(0, age - (FollowThroughTime + cfg.Fall.HoldSeconds)))
				end
			elseif useStaggerAnim then
				if age >= FollowThroughTime then
					pulse.releasing = true
					releaseStep = math.min(dt, math.max(0, age - FollowThroughTime))
				end
			elseif holding == false then
				if pulse.sawHold or age >= PredictionHoldGrace then
					pulse.releasing = true
				end
			elseif holding == nil and age >= DefaultHoldEnd then
				pulse.releasing = true
			end
		end

		local releaseWeight = 1.0
		if pulse.releasing then
			pulse.releaseAge += releaseStep
			releaseWeight = 1 - CubicOut(math.clamp(pulse.releaseAge / activeReleaseSeconds, 0, 1))
		end

		if pulse.gain < 0.001 or pulse.fade < 0.001 or (pulse.releasing and pulse.releaseAge >= activeReleaseSeconds) or age > MaxPulseAge then
			state[key] = nil
			continue
		end

		local weight = pulse.gain * pulse.fade * releaseWeight
		local dir = pulse.dir
		local bend = Vector3.yAxis:Cross(dir)
		local finalScale = if pulse.final then 1.15 else 1.0

		local bendAmt = SampleCurve(age, BendCurve)
		local twistAmt = SampleCurve(age, TwistCurve)
		local headAmt = SampleCurve(age, HeadCurve)
		local armAmt = SampleCurve(age, ArmCurve)
		local distalAmt = SampleCurve(age, DistalCurve)
		local crouchAmt = SampleCurve(age, CrouchCurve)

		-- 在 Hit 僵直保持期内叠加轻微余震与呼吸缓晃，避免像卡帧定格。
		local holdAge = math.max(0, age - FollowThroughTime)
		if holdAge > 0 then
			local tremor = math.sin(holdAge * 13) * 0.04 * math.exp(-holdAge * 1.4)
			local breathe = math.sin(holdAge * 5.2) * 0.03
			bendAmt += tremor + breathe
			headAmt += tremor * 1.3 + breathe * 1.2
			armAmt += tremor * 0.8
			crouchAmt = math.clamp(crouchAmt + breathe * 0.6, 0, 1.05)
		end

		AddRotation(rotations, "Waist", (bend * (math.rad(22) * bendAmt * finalScale)
			+ Vector3.yAxis * (pulse.twistSign * math.rad(19) * twistAmt * finalScale)) * weight)
		AddRotation(rotations, "Root", bend * (math.rad(5) * bendAmt * finalScale * weight))
		AddRotation(rotations, "Neck", (bend * (math.rad(18) * headAmt * finalScale)
			- Vector3.yAxis * (pulse.twistSign * math.rad(14) * twistAmt * finalScale)) * weight)

		for _, sideEntry in { { name = "Left", sign = -1 }, { name = "Right", sign = 1 } } do
			local prefix = sideEntry.name
			local side = sideEntry.sign
			local nearBias = -dir.X * side
			local armScale = (1.0 + 0.25 * nearBias) * finalScale

			local shoulder = (Vector3.zAxis * (side * math.rad(22)) + bend * math.rad(14)) * (armScale * armAmt)
				- Vector3.xAxis * (math.rad(6) * math.max(0, -bendAmt))
			local elbow = Vector3.xAxis * (math.rad(24) * (1.0 + 0.25 * nearBias) * armAmt)
			local wrist = (Vector3.xAxis * (side * math.rad(8)) + Vector3.zAxis * (-side * math.rad(8))) * distalAmt

			AddRotation(rotations, prefix .. "Shoulder", shoulder * weight)
			AddRotation(rotations, prefix .. "Elbow", elbow * weight)
			AddRotation(rotations, prefix .. "Wrist", wrist * weight)

			local legDrop = 0.14 * crouchAmt * (1.0 + 0.12 * nearBias)
			local theta = math.acos(math.clamp(1 - legDrop / (2 * pulse.legHalf), 0.35, 1))
			AddRotation(rotations, prefix .. "Hip", (Vector3.xAxis * theta - bend * (math.rad(4) * bendAmt)) * weight)
			AddRotation(rotations, prefix .. "Knee", Vector3.xAxis * (-2 * theta * weight))
			AddRotation(rotations, prefix .. "Ankle", Vector3.xAxis * (theta * weight))
		end

		local horizontalShift = if pulse.final then 0.06 else 0.012
		translation += (dir * (horizontalShift * crouchAmt) - Vector3.yAxis * (0.14 * crouchAmt)) * weight
	end
	return rotations, translation
end

return Impact
