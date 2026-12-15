-- 本地演员、原创动画轨与贴地路径，所有时间取自同一可回放的演出时钟。
--!strict
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Models = require(RS.Scripts.Shared.ModelTemplates)
local Config = require(RS.Scripts.Shared.GameConfig)
local Poses = require(script.Parent.OpeningPoses)
local Animations = RS:WaitForChild("OpeningAnimations")
local V = Vector3.new
local up = Vector3.yAxis
local X = Vector3.xAxis
local function ease(t: number, a: number, b: number): number
	local u = math.clamp((t - a) / (b - a), 0, 1)
	return u * u * (3 - 2 * u)
end
local function rig(parent: Folder, m: Model, kind: string): any
	local h = m:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = m:FindFirstChild("HumanoidRootPart") :: BasePart
	m.PrimaryPart = root
	h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	h.EvaluateStateMachine = false
	local motors: { [string]: Motor6D } = {}
	local parts: { BasePart } = {}
	for _, v in m:GetDescendants() do
		if v:IsA("BasePart") then
			v.Anchored = v == root
			v.CanCollide = false
			v.CanTouch = false
			v.CanQuery = false
			if v ~= root then
				table.insert(parts, v)
			end
		elseif v:IsA("LuaSourceContainer") or v:IsA("Tool") then
			v:Destroy()
		elseif v:IsA("Motor6D") and v.Part1 then
			motors[v.Part1.Name] = v
		end
	end
	root.CFrame = CFrame.new(0, -100, 0)
	m.Parent = parent
	local animator = h:FindFirstChildOfClass("Animator") or Instance.new("Animator", h)
	local tracks: { [string]: AnimationTrack } = {}
	local names: { string } = if kind == "Player"
		then { "SoulLoss", "Wake" }
		elseif kind == "Doll" then { "Vessel", "Run" }
		else { "Run" }
	for _, name in names do
		local anim = Animations:FindFirstChild(name) :: Animation?
		if name == "Run" then
			local run = Instance.new("Animation", m)
			run.AnimationId = Config.Assets.Animations.R15.Run
			anim = run
		end
		if anim then
			local ok, track = pcall(function()
				return animator:LoadAnimation(anim :: Animation)
			end)
			if ok then
				tracks[name] = track
			end
		end
	end
	return {
		model = m,
		root = root,
		torso = m:FindFirstChild("UpperTorso") or root,
		parts = parts,
		floorY = nil :: number?,
		height = math.max(2, h.HipHeight + root.Size.Y * 0.5),
		tracks = tracks,
		motors = motors,
	}
end
local function groundClamp(actor: any, floorY: number)
	local minBottom = math.huge
	for _, part: BasePart in actor.parts do
		if part.Parent then
			local cf = part.CFrame
			local s = part.Size
			local halfY = (math.abs(cf.RightVector.Y) * s.X + math.abs(cf.UpVector.Y) * s.Y + math.abs(cf.LookVector.Y) * s.Z)
				* 0.5
			local bottom = cf.Position.Y - halfY
			if bottom < minBottom then
				minBottom = bottom
			end
		end
	end
	local targetY = floorY + 0.02
	if minBottom < targetY then
		actor.root.CFrame += up * (targetY - minBottom)
	end
end
local function animate(actor: any, name: string, time: number)
	local track = actor.tracks[name]
	if actor.track ~= track then
		if actor.track then
			actor.track:Stop(0)
		end
		actor.track = track
	end
	if track and track.Length > 0 then
		if not track.IsPlaying then
			track:Play(0, 1, 0)
		end
		track.TimePosition = if name == "Run" then time % track.Length else math.clamp(time, 0, track.Length - 0.002)
		return
	end
	local keys = (Poses.clips :: any)[name]
	if not keys then
		return
	end
	local i = 2
	while i < #keys and time > keys[i][1] do
		i += 1
	end
	local a, b = keys[i - 1], keys[i]
	local first, last = Poses.pose(a), Poses.pose(b)
	for n, j in actor.motors do
		if first[n] then
			j.Transform = first[n]:Lerp(last[n], ease(time, a[1], b[1]))
		end
	end
end
local function place(a: any, pos: Vector3, dir: Vector3, angle: number, lift: number, low: number)
	local height = a.height * (1 - low) + 0.66 * low
	local p = pos + up * (height + lift)
	a.root.CFrame = CFrame.lookAt(p, p + dir) * CFrame.Angles(math.rad(angle), 0, 0)
end
local function roster(): { number }
	local me = Players.LocalPlayer
	local ids = { me.UserId }
	local function add(id: number)
		if #ids < 4 and not table.find(ids, id) then
			table.insert(ids, id)
		end
	end
	pcall(function()
		local data: any = game:GetService("TeleportService"):GetLocalPlayerTeleportData()
		if data and type(data.teamMemberUserIds) == "table" then
			for _, id in data.teamMemberUserIds do
				if type(id) == "number" then
					add(id)
				end
			end
		end
	end)
	if #ids == 1 then
		for _, p in Players:GetPlayers() do
			add(p.UserId)
		end
	end
	return ids
end
local function new(parent: Folder, simulate: number): any
	local template = assert(Models.FindCharacter("WhiteR15-People"), "Opening requires WhiteR15-People")
	local ids = roster()
	local team: { any } = {}
	for i = 1, if simulate > 0 then simulate else #ids do
		local id = ids[i] or ids[1]
		team[i] = rig(parent, template:Clone(), "Player")
		task.spawn(function()
			local ok, model = pcall(function()
				local p = Players:GetPlayerByUserId(id)
				local h = p and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				local desc = if h then h:GetAppliedDescription() else Players:GetHumanoidDescriptionFromUserIdAsync(id)
				return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
			end)
			if not ok then
				return
			end
			if not parent.Parent or parent:GetAttribute("Locked") then
				model:Destroy()
				return
			end
			local replacement = rig(parent, model, "Player")
			team[i].model:Destroy()
			team[i] = replacement
		end)
	end
	local doll = rig(parent, template:Clone(), "Doll")
	local extras: { any } = {}
	local crowdSize = if game:GetService("UserInputService").TouchEnabled then 8 else 12
	for i = 1, crowdSize do
		extras[i] = rig(parent, template:Clone(), "Extra")
	end
	local currentTime = 0
	local adjust = game:GetService("RunService").PreSimulation:Connect(function()
		for i, a in team do
			local q = currentTime - (i - 1) * 0.085
			local wake = q - 14.5
			local w = ease(wake, 0.45, 1.16) * (1 - ease(wake, 1.9, 2.61))
			local function bend(n: string, x: number, y: number, z: number)
				local j = a.motors[n]
				if j then
					j.Transform = CFrame.Angles(math.rad(x * w), math.rad(y * w), math.rad(z * w))
				end
			end
			if w > 0 then
				if i == 2 then
					bend("RightUpperArm", 55, 22, 20)
					bend("RightLowerArm", 128, 0, 0)
				elseif i == 3 then
					bend("LeftUpperArm", 30, -14, 0)
					bend("RightUpperArm", 32, 14, 0)
					bend("RightLowerArm", 60, 0, 0)
					bend("LeftLowerArm", 60, 0, 0)
				elseif i == 4 then
					bend("Head", 4, -46, 9)
					bend("RightUpperArm", 0, 0, 14)
				end
			end
		end
	end)
	parent.Destroying:Once(function()
		adjust:Disconnect()
	end)
	local function sample(t: number)
		currentTime = t
		local teamPositions = {
			V(45.2, 0.1, 11.24),
			V(43.6, 0.1, 7.84),
			V(43.6, 0.1, 14.64),
			V(42.0, 0.1, 11.24),
		}
		for i, a in team do
			local q = t - (i - 1) * 0.085
			local wake = q - 14.5
			local pos = teamPositions[i]
			if wake < 0 then
				place(a, pos, X, 0, 0, 0)
				animate(a, "SoulLoss", q)
			else
				local riseLow = 0.52 * ease(wake, 0.12, 1.08) + 0.48 * ease(wake, 2.02, 2.82)
				local low = math.max(0, 1 - riseLow)
				local turn = math.pi * (ease(wake, 1.88, 2.38) - ease(wake, 2.44, 3.1))
				place(
					a,
					pos,
					V(math.cos(turn), 0, math.sin(turn)),
					89 * (1 - ease(wake, 0.12, 1.08)),
					0,
					low
				)
				animate(a, "Wake", wake)
			end
			groundClamp(a, 0.095)
		end
		local w = t - 8.5
		local pos = V(56, 0.1, 11.24)
		if t < 11.5 then
			local dollLow = 1 - 0.52 * ease(w, 0.32, 1.06) - 0.48 * ease(w, 2.24, 2.95)
			place(doll, pos, -X, 90 * (1 - ease(w, 0.32, 1.06)), 0, dollLow)
			animate(doll, "Vessel", w)
			groundClamp(doll, 0.095)
		elseif t < 14.55 then
			local dir = -X
			if t < 12.18 then
				local s = math.clamp((t - 11.5) / 0.68, 0, 1)
				local p0 = V(56, 0.1, 11.24)
				local p1 = V(51.5, 0.1, 2.2)
				local p2 = V(40.5, 0.1, 3.6)
				local omt = 1 - s
				pos = p0 * (omt * omt) + p1 * (2 * omt * s) + p2 * (s * s)
				local tangent = (p1 - p0) * (2 * omt) + (p2 - p1) * (2 * s)
				if tangent.Magnitude > 0.001 then
					dir = tangent.Unit
				end
			elseif t < 12.86 then
				local u = (t - 12.18) * 8
				pos = V(-74, 13.7 + u * 0.5, -16 - u)
				dir = -Vector3.zAxis
			elseif t < 13.48 then
				pos = V(-74, 20.2, -36 - (t - 12.86) * 17)
				dir = -Vector3.zAxis
			else
				pos = V(-74 + (t - 13.48) * 12, 20.1, -67)
				dir = X
			end
			place(doll, pos, dir, 0, 0, 0)
			animate(doll, "Run", w)
			groundClamp(doll, if t < 12.18 then 0.095 else pos.Y)
		else
			doll.root.CFrame = CFrame.new(-64, 23, -68)
		end
		if t < 12.9 or t > 14.55 then
			return
		end
		for i, a in extras do
			local dt = t - 13.48
			local dir = if i % 2 == 0 then X else -X
			local p = V(-66 + (i % 4) * 5, 20.1, -72 + math.floor(i / 4) * 4) + dir * (dt * 4)
			if i == 1 then
				p = V(-68, 20.1, -75 + dt * 13)
				dir = Vector3.zAxis
			end
			place(a, p, dir, 0, 0, 0)
			animate(a, "Run", t * 0.68 + i * 0.13)
		end
	end
	return { team = team, doll = doll, sample = sample }
end
return { new = new, ease = ease }
