-- 离线验证正式搬运模块的肩位、路径、补位与取消。
local R = require("@lune/roblox")
local B = require("./Boundary")
local Carry = require("./Carry")
local Physics = require("./PhysicsConfig")
local F, V = R.CFrame, R.Vector3
local stackConfig = Physics.CarryStack
local duration = Physics.Presentation.Carry.LiftSeconds
local count = 0
local function check(ok, name)
	assert(ok, name)
	count += 1
end
local function near(a, b)
	return math.abs(a - b) < 1e-4
end
local function sameFrame(a, b)
	return (a.Position - b.Position).Magnitude < 1e-4
		and (a.RightVector - b.RightVector).Magnitude < 1e-4
		and (a.UpVector - b.UpVector).Magnitude < 1e-4
end
local function part(parent, name, size, frame)
	local value = R.Instance.new("Part")
	value.Name, value.Size, value.CFrame, value.Parent = name, size, frame, parent
	return value
end
B.unequip = function(humanoid)
	local weapon = humanoid.Parent:FindFirstChild("Gun4_0")
	if weapon then weapon.Parent = B.backpack end
end
B.equip = function(humanoid, weapon) weapon.Parent = humanoid.Parent end
B.now = 1
local character = R.Instance.new("Model")
local size = V.new(2, 1.6, 1)
part(character, "HumanoidRootPart", size, F.identity)
local shoulder = part(character, "UpperTorso", size, F.new(0, 4, 0))
local humanoid = R.Instance.new("Humanoid")
humanoid.Health, humanoid.Parent = 100, character
B.backpack = R.Instance.new("Backpack")
local tool = R.Instance.new("Tool")
tool.Name, tool.Parent = "Gun4_0", character
local player = {Character=character, FindFirstChild=function(_, name) return if name == "Backpack" then B.backpack else nil end}
local function take(layer)
	local model = R.Instance.new("Model")
	local from = F.new(0, 0, -4) * F.Angles(math.pi / 2, 0, 0)
	model.PrimaryPart = part(model, "HumanoidRootPart", size, from)
	part(model, "UpperTorso", size, from)
	local item = {kind="Body", model=model, version=0}
	check(Carry.Take(item, player, layer), "valid body pickup")
	check(sameFrame(item.model.UpperTorso.CFrame, from) and sameFrame(item.carryTransition.from, from), "keep source pose on pickup")
	check(sameFrame(item.carryTarget.CFrame, shoulder.CFrame:ToObjectSpace(from)), "attachment starts on the actual torso")
	return item
end
local items = {}
for layer = 0, 31 do
	local item = take(layer)
	table.insert(items, item)
	Carry.Restack(items)
	check(item.carryLayer == layer, "uses final layer at pickup")
	check(item.carryTransition.started == 1 and sameFrame(item.carryTransition.from, item.model.UpperTorso.CFrame), "adding layers preserves lift origins")
	check(item.carryJitter ~= nil and item.carryJitter.Position.Magnitude <= 0.12, "lv1 carry jitter within bounds")
	local unjittered = item.carryBaseOffset * item.carryJitter:Inverse()
	local position = unjittered.Position
	if layer == 0 then
		check(Physics.ShoulderOffset.X < 0, "left shoulder anchor uses negative X offset")
		check(sameFrame(unjittered, F.new(Physics.ShoulderOffset) * Physics.ShoulderRotation), "base shoulder pose")
	else
		local previous = (items[layer].carryBaseOffset * items[layer].carryJitter:Inverse()).Position
		local gap = if layer == 1 then stackConfig.SecondGap elseif layer == 2 then stackConfig.ThirdGap
			else stackConfig.NextGap * stackConfig.GapDecay ^ (layer - 3)
		check(position.Y > previous.Y and near(position.Y - previous.Y, gap), "increasing layer heights")
		check(near(position.X - Physics.ShoulderOffset.X, if layer % 2 == 1 then stackConfig.SideOffset else -stackConfig.SideOffset), "alternating layer offsets")
		check(position.Z >= previous.Z - 1e-4 and position.Z <= Physics.ShoulderOffset.Z + stackConfig.BackLimit + 1e-4, "bounded rear offset")
	end
end
check(tool.Parent == character, "picking up and stacking bodies keeps the equipped weapon")
local top = items[32]
local limit = Physics.ShoulderOffset.Y + stackConfig.SecondGap + stackConfig.ThirdGap + stackConfig.NextGap / (1 - stackConfig.GapDecay)
check((top.carryBaseOffset * top.carryJitter:Inverse()).Position.Y < limit, "32 bodies stay below the height limit")
local first = items[1]
local function sample(item, t)
	Carry.AdvanceTransition(item, B.now + duration * t)
	return shoulder.CFrame * item.carryTarget.CFrame
end
local takeoff = sample(first, .2).Position
local firstFinish = (shoulder.CFrame * first.carryBaseOffset).Position
check(takeoff.Y > first.carryTransition.from.Position.Y and takeoff.Z > -4 and takeoff.Z < firstFinish.Z, "parabola arcs upward while advancing toward target")
local apex = sample(top, .40).Position
local finish = (shoulder.CFrame * top.carryBaseOffset).Position
check(near(apex.Y - math.max(top.carryTransition.from.Position.Y, finish.Y), 3.2), "parabolic apex clears start and destination heights")
local movement = V.new(3, 1, 2)
shoulder.CFrame += movement
local dip = sample(top, .90).Position
local expectedDip = (1 - 0.35 * 0.5) * stackConfig.SettleDepth
check((dip - finish - movement + V.yAxis * expectedDip).Magnitude < 1e-4, "dips once and tracks a moving shoulder at landing")
check((sample(top, 1).Position - (shoulder.CFrame * top.carryBaseOffset).Position).Magnitude < 1e-4, "finish tracks a moving shoulder")
check(top.carryImpactSway ~= nil, "landing injects impact sway")
check(top.carryTransition == nil, "lift clears on completion")
for _, item in items do sample(item, 1) end
B.now += duration
Carry.Detach(table.remove(items))
Carry.Restack(items)
check(items[31].carryLayer == 30 and items[31].carryTransition == nil, "top removal does not disturb lower layers")
Carry.Detach(table.remove(items, 2))
local shifted = items[2]
local from = shifted.carryTarget.CFrame
Carry.Restack(items)
check(first.carryTransition == nil and shifted.carryLayer == 1 and sameFrame(shifted.carryTransition.from, from), "middle removal shifts only higher layers")
Carry.AdvanceTransition(shifted, B.now + stackConfig.RestackSeconds * .5)
local halfway = shifted.carryTarget.CFrame
check(near(halfway.Position.Y, (from.Position.Y + shifted.carryBaseOffset.Position.Y) * .5), "supplementary move interpolates")
B.now += stackConfig.RestackSeconds * .5
local nextShifted = items[3]
Carry.AdvanceTransition(nextShifted, B.now)
local activePose = nextShifted.carryTarget.CFrame
Carry.Detach(table.remove(items, 2))
Carry.Restack(items)
check(nextShifted.carryLayer == 1 and sameFrame(nextShifted.carryTransition.from, activePose), "second removal rebases the active transition")
local lifting = take(#items)
table.insert(items, lifting)
Carry.AdvanceTransition(lifting, B.now + .1)
B.now += .1
activePose = shoulder.CFrame * lifting.carryTarget.CFrame
Carry.Detach(table.remove(items, 2))
Carry.Restack(items)
check(lifting.carryTransition.kind == "Lift" and sameFrame(lifting.carryTransition.from, activePose), "shift a lifting body from its current target")
for _, item in items do
	Carry.Detach(item)
	check(not item.carryTransition and not item.carryLayer and not item.carryTarget and not item.carryResources
		and not item.model.UpperTorso:FindFirstChild("CarryAnchor"), "detach cancels the entire transition")
end
shoulder.Size = size * 1.5
local scaled = take(1)
local offset = (Physics.ShoulderOffset + V.new(stackConfig.SideOffset, stackConfig.SecondGap, stackConfig.BackStep)) * 1.5
check(scaled.carryJitter ~= nil, "scaled lv1 keeps carry jitter")
check(sameFrame(scaled.carryBaseOffset * scaled.carryJitter:Inverse(), F.new(offset) * F.Angles(0, stackConfig.Yaw, 0) * Physics.ShoulderRotation), "layer scales with the player's torso")
tool.Parent = B.backpack
Carry.Static(scaled, F.identity)
check(tool.Parent == B.backpack, "station drop-off leaves a holstered weapon in the backpack")
local dropped = take(0)
Carry.Detach(dropped)
check(tool.Parent == B.backpack, "detaching the last body does not auto-equip the weapon")
check(not shoulder:FindFirstChild("WhiteBodyShoulder"), "all shoulder attachments released")

-- 验证 Lv.2~Lv.5 专属挂载点与分层槽位，以及升级时的无缝重排
local function attachRig(rigName)
	local old = character:FindFirstChild("CarryBackRig")
	if old then old:Destroy() end
	local rig = R.Instance.new("Model")
	rig.Name = "CarryBackRig"
	rig:SetAttribute("TemplateName", rigName)
	local rootPart = part(rig, "RootPart", V.new(0.2, 0.2, 0.2), F.new(0, 1, 5))
	rig.PrimaryPart = rootPart
	rig.Parent = character
	return rig, rootPart
end

local function takeWithLevel(layer, level)
	local model = R.Instance.new("Model")
	local from = F.new(0, 0, -4) * F.Angles(math.pi / 2, 0, 0)
	model.PrimaryPart = part(model, "HumanoidRootPart", size, from)
	part(model, "UpperTorso", size, from)
	local item = {kind="Body", model=model, version=0}
	check(Carry.Take(item, player, layer, level), "valid rig body pickup level " .. tostring(level))
	return item
end

-- Lv.2 背架：3 槽均挂载在 CarryBackRig.PrimaryPart 上，且高度逐层递增
local _, frameRoot = attachRig("CarryRig_T1")
local frameItems = {}
for layer = 0, 2 do
	local item = takeWithLevel(layer, 2)
	table.insert(frameItems, item)
	check(item.carryTarget.Parent == frameRoot, "lv2 attaches to CarryBackRig.PrimaryPart")
	check(item.model:GetAttribute("CarryPose") == "Loose", "lv2 uses loose ragdoll pose")
	check(item.carryJitter ~= nil, "lv2 attaches carry jitter")
	if layer > 0 then
		check(item.carryBaseOffset.Position.Y > frameItems[layer].carryBaseOffset.Position.Y, "lv2 rack slots climb vertically")
	end
end

-- 升级 Lv.2 -> Lv.3（销毁旧 CarryBackRig 并挂载新 CarryBackRig）后调用 Restack 应无缝重挂到新载体
local _, basketRoot = attachRig("CarryRig_T2")
Carry.Restack(frameItems, 3)
for _, item in frameItems do
	check(item.carryTarget.Parent == basketRoot, "restack rebinds carryTarget to new rig PrimaryPart")
	check(item.carryLevel == 3, "restack updates carryLevel")
	check(item.model:GetAttribute("CarryPose") == "Loose", "restack keeps loose ragdoll pose")
	check(item.carryJitter ~= nil, "restack preserves carry jitter")
	local alignPos = item.carryResources:FindFirstChildOfClass("AlignPosition")
	local alignOri = item.carryResources:FindFirstChildOfClass("AlignOrientation")
	check(alignPos and alignPos.Attachment1 == item.carryTarget, "AlignPosition rebinds to new target")
	check(alignOri and alignOri.Attachment1 == item.carryTarget, "AlignOrientation rebinds to new target")
end
for _, item in frameItems do Carry.Detach(item) end

-- Lv.3（8 人）、Lv.4（14 人金字塔）、Lv.5（20 人高塔）槽位分布检查
local basketItems = {}
for layer = 0, 7 do
	local item = takeWithLevel(layer, 3)
	table.insert(basketItems, item)
	check(item.carryTarget.Parent == basketRoot, "lv3 attaches to basket")
	check(item.model:GetAttribute("CarryPose") == "Loose", "lv3 uses loose ragdoll pose")
	check(item.carryJitter ~= nil, "lv3 attaches carry jitter")
end
for _, item in basketItems do Carry.Detach(item) end

local _, wagonRoot = attachRig("CarryRig_T3")
local wagonItems = {}
for layer = 0, 13 do
	local item = takeWithLevel(layer, 4)
	table.insert(wagonItems, item)
	check(item.carryTarget.Parent == wagonRoot, "lv4 attaches to wagon")
	check(item.model:GetAttribute("CarryPose") == "Loose", "lv4 uses loose ragdoll pose")
	check(item.carryJitter ~= nil, "lv4 attaches carry jitter")
end
local wagonApexY = wagonItems[14].carryBaseOffset.Position.Y
check(wagonApexY > wagonItems[1].carryBaseOffset.Position.Y + 3, "lv4 forms multi-layer pyramid")
for _, item in wagonItems do Carry.Detach(item) end

local _, cartRoot = attachRig("CarryRig_T4")
local cartItems = {}
for layer = 0, 19 do
	local item = takeWithLevel(layer, 5)
	table.insert(cartItems, item)
	check(item.carryTarget.Parent == cartRoot, "lv5 attaches to shopping cart")
	check(item.model:GetAttribute("CarryPose") == "Loose", "lv5 uses loose ragdoll pose")
	check(item.carryJitter ~= nil, "lv5 attaches carry jitter")
end
check(cartItems[20].carryBaseOffset.Position.Y > wagonApexY, "lv5 pyramid apex is higher than lv4")
-- 验证极端位移/超距不会触发 Carry.Drop 甩出白膜
local testCartItem = cartItems[1]
local testTorso = testCartItem.model.UpperTorso
testTorso.CFrame = F.new(0, 50, 0)
check(not Carry.Update(testCartItem, B.now), "shaking or lagging does not drop carried body")
check(not Carry.Update(testCartItem, B.now + 0.6), "sustained desync resets position instead of dropping")
check(testCartItem.holder == player, "carried body remains held after recovery")
for _, item in cartItems do Carry.Detach(item) end

print("PASS", count, "carry stack assertions")
