-- 重获自由：十八镜绝对时间轴，三十秒后保持合影。
--!strict
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local Actors = require(script.Parent.OpeningActors)
local Stage = require(script.Parent.FinaleStage)
local ease = Actors.ease
local V = Vector3.new
local X, Y, Z = Vector3.xAxis, Vector3.yAxis, Vector3.zAxis
local street = V(0, 20.1, -67)
local altar = V(45, 0.1, 11.24)
local cuts = { 0, 1.6, 3.0, 4.6, 6.3, 7.7, 9.3, 10.7, 12.2, 13.7, 15.1, 16.6, 18.6, 20.6, 22.1, 23.6, 25.1, 27.4 }
local function shot(t: number): number
	for i = #cuts, 2, -1 do
		if t >= cuts[i] then
			return i
		end
	end
	return 1
end
local function distance(t: number): number
	local d = math.clamp(t - 16.83, 0, 2.83)
	return 10 * (if d < 0.44 then d * d / 0.88 else d - 0.22)
end
local function lane(i: number, n: number): number
	local order = { { 0 }, { -0.5, 0.5 }, { 0, -1, 1 }, { -0.5, 0.5, -1.5, 1.5 } }
	return order[n][i] * 4.25
end
local function setup(holder: Folder, cast: any, fx: any, clean: (() -> ()) -> (), frame: any)
	local machine = workspace.NeonContractDistrict.AutomationLine.AutoSmelterMachine
	local belt = machine.Colliders.FurnaceBelt.Position + V(-2.4, 0.85, 0)
	local inlet = machine.FurnaceInletAnchor.Position
	local output = (machine:FindFirstChild("Outputconduitglow1", true) :: BasePart).Position + V(0, 0, 1.5)
	if machine:GetAttribute("Unlocked") == false then
		for _, p in machine:GetDescendants() do
			if p:IsA("MeshPart") and p.Transparency == 1 then
				p.Transparency = 0
				clean(function()
					if p.Parent and machine:GetAttribute("Unlocked") == false then
						p.Transparency = 1
					end
				end)
			end
		end
	end
	local clock = 0
	local n = #cast.team
	local function updatePose()
		for i, a in cast.team do
			if a.face then
				local blink = ease(clock, 12.94, 13.32) * (1 - ease(clock, 14, 14.55))
				a.face.LeftEyeClosed = blink
				a.face.RightEyeClosed = blink
			end
			if a.track and a.track.Length > 0 then
				continue
			end
			local arms = ease(clock, 7, 7.9) * (1 - ease(clock, 8.6, 9.6))
				+ ease(clock, 11.6, 12.45) * (1 - ease(clock, 14.1, 15))
			local jump = ease(clock, 19.68, 20.32)
			for _, s in { "Left", "Right" } do
				local sign = if s == "Left" then -1 else 1
				local arm = a.motors[s .. "UpperArm"]
				if arm then
					arm.Transform = CFrame.Angles(
						arms * 1.1,
						0,
						sign * (0.12 + arms * 0.38 + jump * (if i == 2 then 1.5 else 2.25))
					)
				end
			end
		end
	end
	local c = Run.PreSimulation:Connect(updatePose)
	clean(function()
		c:Disconnect()
	end)
	cast.sample = function(t: number)
		local lt = Actors.finaleLegacyTime(t)
		clock = lt
		local doll = belt:Lerp(inlet + X * 3.4, ease(lt, 0, 2))
		cast.doll.root.CFrame = if lt < 2
			then CFrame.new(doll) * CFrame.Angles(math.pi / 2, 0, -math.pi / 2)
			else CFrame.new(0, -100, 0)
		for i, a in cast.team do
			local z = lane(i, n)
			local q = lt - (i - 1) * 0.067
			local pos, dir = street + Z * z, X
			local anim, at = "Still", 0
			if lt < 4.08 then
				pos = V(output.X + z, 0.1, output.Z + 7)
				dir = -Z
				anim = "Return" .. i
				at = ease(lt, 2, 3.25) * 1.47
			elseif lt < 10.1 then
				pos = altar + Z * z - X * (ease(q, 5.4, 6.05) - ease(q, 6.8, 7.9)) * 0.64
				anim = "Resist" .. i
				at = math.max(0, q - 4.45)
			elseif lt < 16.93 then
				anim = "Return" .. i
				at = math.max(0, q - 10.8)
				if n == 1 and lt >= 15 then
					at = 4.01 + ease(lt, 15, 16.86) * 1.95
				end
			elseif lt < 19.72 then
				pos += X * distance(q)
				anim = "Run"
				at = t * 0.91
			else
				local jump = 1 - (1 - ease(lt, 19.72, 20.35)) ^ 2
				pos = street + V(29 - (if i > 2 then 0.85 else 0), 240 + 2.55 * jump - (if i > 2 then 0.65 else 0), z)
				anim = "Leap" .. i
				at = 0.17 + 0.63 * jump
			end
			local root = pos + Y * a.height
			a.root.CFrame = CFrame.lookAt(root, root + dir)
			if anim ~= "Still" and anim ~= "Run" and not a.loaded then
				a.loaded = true
				local animator = a.model:FindFirstChildWhichIsA("Animator", true)
				local folder = RS:FindFirstChild("FinaleAnimations")
				if animator and folder then
					for _, prefix in { "Resist", "Return", "Leap" } do
						local name = prefix .. i
						local clip = folder:FindFirstChild(name)
						if clip then
							local ok, track = pcall(function()
								return animator:LoadAnimation(clip)
							end)
							if ok then
								a.tracks[name] = track
							end
						end
					end
				end
			end
			Actors.animate(a, anim, at)
		end
	end
	Stage.setup(holder, cast, fx, clean, street, altar, output, lane, shot)
	frame.Line.Position = UDim2.fromOffset(610, 314)
end
local function film(camera: Camera, cast: any, fx: any, t: number, _ending: number, soul: Vector3)
	local i = shot(t)
	local u = ease(t, cuts[i], cuts[i + 1] or 30)
	local lt = Actors.finaleLegacyTime(t)
	local n = #cast.team
	local depth = math.max(
		10,
		(2.125 * (n - 1) + 2.5) * 2.45 / math.max(0.55, camera.ViewportSize.X / math.max(1, camera.ViewportSize.Y))
	)
	local pos, target, fov = Vector3.zero, soul, 52
	local eye: Vector3 = fx.eye
	local hero: Vector3 = cast.team[1].root.Position
	if i == 1 then
		pos = soul + V(-6 + u, 3.4, -4.7)
	elseif i == 2 then
		pos = V(math.min(-11.2, soul.X - 1.7), 7.48, -30.1)
		target = soul:Lerp(V(-9.9, 4.45, -26.84), u)
		fov = 43
	elseif i == 3 then
		pos = soul + V(3.3 + u * 2.6, 1, 2 - u * 2.7)
		target = soul:Lerp(hero + Y, 0.36 * u)
	elseif i == 4 then
		pos = hero + V(4 - u, 6 + u * 3, -6)
		target = hero - Y
	elseif i == 5 then
		pos = eye + V(-6 - u * 2, 0, -0.6)
		fov = 43 + u * 10
	elseif i == 6 then
		pos = altar + V(2.5 + u * 1.6, 4.5, -3.6)
		target = eye - Y * 1.1
		fov = 58
	elseif i == 7 then
		pos = soul + V(-4, 1, 7 - u * 2)
		target = soul:Lerp(eye, 0.28)
	elseif i == 8 then
		pos = altar + V(8.55, 4.8, 10.8 - u * 1.8)
		target = altar + V(3.9, 4.3, 0)
		fov = 68
	elseif i == 9 then
		pos = altar + V(2 - u, 6.5, -4.5)
		target = eye - Y * 1.6
		fov = 52 + u * 14
	elseif i == 10 then
		pos = hero + V(6 + u * 2, 4, 3)
		target = hero
	elseif i == 11 then
		pos = soul + V(3 + depth * u, 0.45, 0)
	elseif i == 12 then
		pos = hero + V(5.9 - u, 1.45, 2.4)
		target = hero + V(1.1, 1, 0)
		fov = 46
	elseif i == 13 then
		pos = street + V(depth + 2 + u, 4.6, 1 - u)
		target = street + Y * 3.8
	elseif i == 14 then
		pos = hero + V(5.7 + u * 2, 1.5, -1.5)
		target = hero + Y
	elseif i == 15 then
		pos = street + V(-depth - 3 * u, 2.5 + u, 0)
		target = street + V(6, 5, 0)
		fov = 60
	elseif i == 16 then
		pos = street + V(-depth + u * 2, 2, 0)
		target = street + V(12, 6, 0)
		fov = 60
	elseif i == 17 then
		pos = street + V(distance(lt) - depth, 1.18 + u, 1.5 - u)
		target = street + V(distance(lt) + 1, 3.4, 0)
		fov = 63
	else
		local drift = math.max(0, lt - 20.4)
		pos = street
			+ V(
				29 + depth + 4.4 - u + 0.28 * math.cos(drift * 0.52),
				242 + 0.12 * math.sin(drift * 0.63),
				0.48 * math.sin(drift * 0.37)
			)
		target = street + V(29, 246.1, 0)
	end
	local hit = 0.16 * math.exp(-math.abs(lt - 5.7) * 6) + 0.34 * math.exp(-math.abs(lt - 8.5) * 8)
	pos += V(math.sin(t * 93), math.sin(t * 107), 0) * hit
	camera.CFrame = CFrame.lookAt(pos, target)
	camera.Focus = CFrame.new(target)
	camera.FieldOfView = fov
	fx.dof.FocusDistance = (pos - target).Magnitude
	fx.dof.InFocusRadius = if i == 12 then 2 else 9
end
local function fade(frame: any, t: number)
	local lt = Actors.finaleLegacyTime(t)
	local function flash(a: number, b: number, c: number): number
		return ease(lt, a, b) * (1 - ease(lt, b, c))
	end
	frame.Fade.BackgroundColor3 = if lt < 3
		then Color3.new()
		elseif lt < 5 then Color3.fromRGB(149, 4, 16)
		else Color3.fromRGB(255, 249, 228)
	frame.Fade.BackgroundTransparency = ease(lt, 0, 0.33)
		* (
			1
			- flash(3.73, 4.08, 4.46)
			- 0.72 * flash(8.45, 8.54, 8.84)
			- flash(9.8, 10.1, 10.52)
			- flash(19.41, 19.72, 20.04)
		)
end
return { setup = setup, cuts = cuts, shot = shot, film = film, fade = fade }
