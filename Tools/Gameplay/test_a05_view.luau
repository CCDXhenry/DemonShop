-- 离线演算 A05 客户端时间线，真实读取归档关节；替代仅限引擎服务、音效和工具位姿调用。
local R = require("@lune/roblox")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local C, V = R.CFrame, R.Vector3
local function folder(name, parent)
	local f = R.Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end
local world = folder("World")
local runtime = folder("GameRuntime", world)
local agents = folder("AutomationAgents", runtime)
local cam = R.Instance.new("Camera")
cam.Name = "CurrentCamera"
cam.CFrame = C.new(9, 4, -20)
cam.Parent = world
local models = R.deserializeModel(fs.readFile("Assets/Models/GameModels.rbxm"))[1]
local bot = models.Characters.AutoClerk:Clone()
for _, p in bot:GetChildren() do
	if p ~= bot.PrimaryPart then
		p:Destroy()
	end
end
bot.Parent = agents
bot.PrimaryPart.CFrame = C.new(12, 1.2, -25)
bot.PrimaryPart.Position = bot.PrimaryPart.CFrame.Position
local src = fs.readFile("Scripts-Game/ReplicatedStorage/Scripts/Client/AutoClerkView.luau")
local scales, poses = {}, {}
src = src:sub((src:find("local View = {}", 1, true)))
src = src:gsub("item.model:ScaleTo%(([^%)]+)%)", "scales[item.model]=%1")
	:gsub("item.model:PivotTo%(([^%)]+)%)", "poses[item.model]=%1")
local view = luau.load(src, {
	environment = {
		workspace = {
			CurrentCamera = cam,
			FindFirstChild = function(_, name)
				return world:FindFirstChild(name)
			end,
		},
		CFrame = C,
		Vector3 = V,
		Color3 = R.Color3,
		scales = scales,
		poses = poses,
		Templates = {
			FindCharacter = function()
				return models.Characters.AutoClerk
			end,
			FindItem = function()
				return models.Items.Potion
			end,
		},
		Sound = { Play = function() end },
		VisualRules = {
			ApplyPotionColor = function(b, q)
				b:SetAttribute("Quality", q)
			end,
		},
		Config = { Automation = { Clerk = { WalkSpeed = 8 } } },
	},
})()
local output = folder("Output", world)
local state = view.new(output)
bot:SetAttribute("ClerkPhase", "IdleAtStation")
view.Step(state, 99)
assert(#state.arms == 20 and #state.beams == 7 and #state.cargo == 0)
local function grip(side)
	local cf = state.visualRoot.CFrame
	for _, key in { "Hull", "Shoulder" .. side, "Elbow" .. side, "Slide" .. side, "Wrist" .. side } do
		local j = state.joints[key]
		cf = cf * j.C0 * j.Transform * j.C1:Inverse()
	end
	return (cf * state.markers["Grip" .. side].CFrame).Position
end
bot:SetAttribute("ClerkPhase", "GoToSigil")
bot:SetAttribute("ClerkCargo", "100.000:10:1,2,3,1,2,1")
for i = 0, 420 do
	local now = 100 + i / 60
	-- 服务器持续向交付点移动，客户端须在取货时稳定对位，离架后不能瞬移。
	local previous = state.visualRoot.CFrame.Position
	local travel = math.min(i / 60 * 8, 60)
	bot.PrimaryPart.CFrame = C.new(12 + travel * 0.8, 1.2, -25 + travel * 0.6)
	bot.PrimaryPart.Position = bot.PrimaryPart.CFrame.Position
	view.Step(state, now)
	if i > 225 then
		assert((state.visualRoot.CFrame.Position - previous).Magnitude <= 18.51 / 60, "A05 catch-up speed")
	end
	if i == 71 or i == 78 or i == 86 then
		local side = if i == 78 then "R" else "L"
		local expected = V.new(if side == "L" then 7.25 else 11.75, if i == 86 then 9.30 else 9.13, -28.95)
		local index = if side == "L" then 1 else 2
		assert((poses[state.cargo[index].model].Position - expected).Magnitude < 0.01)
		assert((grip(side) - expected).Magnitude < 0.01, tostring(grip(side)))
	end
end
assert((state.visualRoot.CFrame.Position - bot.PrimaryPart.Position).Magnitude < 1, "A05 did not converge")
assert(#output:GetChildren() == 6)
for i, item in state.cargo do
	assert(math.abs(scales[item.model] - 0.3) < 0.002 and poses[item.model])
	for k = 1, i - 1 do
		assert((poses[item.model].Position - poses[state.cargo[k].model].Position).Magnitude > 0.65)
	end
end
bot:SetAttribute("ClerkCargo", nil)
view.Step(state, 108)
assert(#output:GetChildren() == 0)
bot:SetAttribute("ClerkCargo", "110.000:1:3")
view.Step(state, 115)
assert(#output:GetChildren() == 1 and state.cargo[1].quality == 3)
bot:SetAttribute("ClerkCargo", "116.000:6:1,2,3,1,2,3")
cam.CFrame = C.new(0, 0, 500)
view.Step(state, 123)
assert(#output:GetChildren() == 6)
for _, beam in state.beams do
	assert(not beam.Enabled)
end
bot.Parent = nil
view.Step(state, 124)
assert(#output:GetChildren() == 0 and state.root == nil)
print("PASS: A05 client timeline, twin grips, six slots, single bottle, teardown")

-- 模拟非均匀渲染帧与重复的复制位置，稳定直飞不应连续切换前倾和刹车。
local function flight(samples)
	local first = samples[1]
	bot.PrimaryPart.CFrame = first[2]
	bot.PrimaryPart.Position = first[2].Position
	bot.Parent = agents
	bot:SetAttribute("ClerkCargo", nil)
	bot:SetAttribute("ClerkPhase", "ReturnToStation")
	local last, peak, peakY, peakLag, peakSpeed, jerks = nil, 0, 0, 0, 0, 0
	for i, sample in samples do
		local t, pose = sample[1], sample[2]
		bot.PrimaryPart.CFrame = pose
		bot.PrimaryPart.Position = pose.Position
		view.Step(state, 200 + t)
		local cur = state.visualRoot.CFrame
		if i > 60 and last then
			local delta = math.abs(math.deg(math.asin(cur.LookVector.Y) - math.asin(last.LookVector.Y)))
			peak = math.max(peak, delta)
			if delta > 5 then
				jerks += 1
			end
			peakY = math.max(peakY, math.abs(cur.Y - last.Y))
			peakLag = math.max(peakLag, (cur.Position - pose.Position).Magnitude)
			peakSpeed = math.max(peakSpeed, (cur.Position - last.Position).Magnitude / (t - samples[i - 1][1]))
		end
		last = cur
	end
	print(
		"Flight samples, pitch step, Y step, lag, peak speed, jerks",
		#samples,
		peak,
		peakY,
		peakLag,
		peakSpeed,
		jerks
	)
	bot.Parent = nil
	view.Step(state, 300)
	assert(peak < 1 and peakY < 0.035 and peakLag < 1, "A05 cruise jitter")
end
local samples = {}
local time = 0
for i = 1, 360 do
	time += ({ 0.012, 0.015, 0.035, 0.014, 0.014, 0.01 })[i % 6 + 1]
	local x = math.floor(time * 20) / 20 * 8
	table.insert(samples, { time, C.new(x, 1.2, 0) })
end
flight(samples)
