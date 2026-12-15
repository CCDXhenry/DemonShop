-- 重获自由：四套反抗、接魂、腾空动作，供 Edit 构建与发布。
--!strict
assert(game.PlaceId == 91202462830255 and not game:GetService("RunService"):IsRunning())
local RS = game.ReplicatedStorage
local SS = game.ServerStorage
local function folder(root: Instance, name: string)
	local f = root:FindFirstChild(name) or Instance.new("Folder")
	f.Name = name
	f.Parent = root
	return f
end
local clips = folder(SS, "FinaleKeyframes")
local targets = folder(RS, "FinaleAnimations")
local function clip(name: string, id: number, frames: { { number } })
	if clips:FindFirstChild(name .. id) then
		return
	end
	local seq = Instance.new("KeyframeSequence")
	seq.Name = name .. id
	seq.Loop = false
	seq.Priority = Enum.AnimationPriority.Action
	for _, v in frames do
		local k = Instance.new("Keyframe")
		k.Time = v[1]
		k.Parent = seq
		local function pose(parent: Instance, n: string, x: number, y: number, z: number)
			local p = Instance.new("Pose")
			p.Name = n
			p.CFrame = CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
			p.EasingStyle = Enum.PoseEasingStyle.Cubic
			p.EasingDirection = Enum.PoseEasingDirection.InOut
			p.Parent = parent
			return p
		end
		local root = pose(k, "HumanoidRootPart", 0, 0, 0)
		local low = pose(root, "LowerTorso", 0, 0, 0)
		local torso = pose(low, "UpperTorso", v[2], v[3] * 0.25, 0)
		pose(torso, "Head", v[4], v[3], 0)
		for _, side in { "Left", "Right" } do
			local s = if side == "Left" then -1 else 1
			local offset = if s == 1 then 3 else 0
			local arm = pose(torso, side .. "UpperArm", v[5 + offset], 0, s * v[6 + offset])
			local elbow = pose(arm, side .. "LowerArm", v[7 + offset], 0, 0)
			pose(elbow, side .. "Hand", v[7 + offset] * -0.17, 0, -s * 6)
			local leg = pose(low, side .. "UpperLeg", v[11 + offset / 3], 0, if name == "Leap" then s * 12 else 0)
			local knee = pose(leg, side .. "LowerLeg", -math.abs(v[11 + offset / 3]) * 1.15, 0, 0)
			pose(knee, side .. "Foot", 0, 0, 0)
		end
	end
	seq.Parent = clips
end
for i = 1, 4 do
	local side = if i % 2 == 0 then 1 else -1
	local idle = { 0, 0, 0, 0, 0, 7, 8, 0, 7, 8, 0, 0 }
	local function hold(t: number)
		local a = table.clone(idle)
		a[1] = t
		return a
	end
	clip(
		"Resist",
		i,
		{
			idle,
			{ 0.58, -7, 0, 20, 18, 9, 24, 26, 11, 20, 0, 0 },
			{ 1.17, 12, side * 13, 6, 55 + i * 8, 15, 61, 78 - i * 9, 20, 60, 16, 9 },
			{ 1.58, -12, side * 26, -4, 42, 33, 61, 52, 18, 65, 20, 12 },
			{ 2.45, -5, -side * 17, 11, 25, 42, 17, 32, 62, 10, 8, 4 },
			{ 3.13, -14, 0, 21, 55 + i * 7, 6, 16, 97, 7, 4, 8, 4 },
			{ 3.93, -18, 0, 22, 87, 6, 8, 104, 5, 5, 7, 8 },
			{ 4.18, 16, 0, 13, 31, 63, 35, 41, 73, 29, 13, 6 },
			hold(5.3),
		}
	)
	clip(
		"Return",
		i,
		{
			idle,
			{ 0.8, 0, 0, 23, 19, 15, 17, 24, 13, 22, 0, 0 },
			{ 1.68, -8, 0, 2, 42, 12, 33, 52, 7, 33, 0, 0 },
			{ 2.14, -12, 0, -14, 24, 13, 66, 30, 7, 62, 0, 0 },
			{ 2.6, 12, 0, 15, 18, 58 + i * 7, 14, 19, 85 - i * 6, 17, 0, 0 },
			{ 3.32, 4, 0, 12, 21, 51, 18, 11, 49, 15, 0, 0 },
			{ 4.01, -5, 0, -23, 23, 12, 57, 18, 12, 69, 0, 0 },
			{ 4.66, 0, side * 38, 5, 6, 12, 15, 8, 35, 10, 0, 0 },
			{ 5.13, 0, side * 24, -8, 4, 8, 10, 11, 55, 6, 0, 0 },
			{ 5.64, -7, 0, 15, 10, 8, 10, if i == 1 then 97 else 22, 9, 12, 0, 0 },
			hold(6),
		}
	)
	local l = { 42, 92, 145, 61 }
	local r = { 151, 91, 145, 132 }
	clip(
		"Leap",
		i,
		{
			idle,
			{ 0.17, -16, 0, 6, -32, 25, 11, -27, 21, 10, 26, 24 },
			{ 0.42, 0, 0, 3, 39, 70, 17, 45, 82, 15, 22, -18 },
			{
				0.8,
				4,
				side * 6,
				-3,
				12,
				l[i],
				if i == 1 then 63 else 13,
				18,
				r[i],
				if i == 4 then 42 else 7,
				if side == 1 then 38 else -20,
				if side == 1 then -22 else 43,
			},
		}
	)
end
