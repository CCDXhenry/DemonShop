-- 药水架陈列回归：验证同品质单瓶、数量牌及动画生命周期
local Roblox = require("@lune/roblox")
local Instance, CFrame, Vector3 = Roblox.Instance, Roblox.CFrame, Roblox.Vector3
local rs = Instance.new("Folder")
local models = Instance.new("Folder")
models.Name = "Models"
models.Parent = rs
local items = Instance.new("Folder")
items.Name = "Items"
items.Parent = models
local template = Instance.new("Tool")
template.Name = "Potion"
local body = Instance.new("Part")
body.Name = "Handle"
body.Parent = template
template.PrimaryPart = body
local light = Instance.new("PointLight")
light.Brightness = 2
light.Parent = body
template.Parent = items
local ui = Instance.new("Folder")
ui.Name = "UI"
ui.Parent = rs
for _, candidate in Roblox.deserializeModel(require("@lune/fs").readFile("Assets/UI/ProjectTemplates.rbxm")) do
	if candidate.Name == "PotionShelfCountGui" then
		candidate.Parent = ui
		break
	end
end
local countGui = assert(ui:FindFirstChild("PotionShelfCountGui"), "archived count GUI is available for restore")
local countFrame = countGui.CountFrame
local countText = countFrame.CountText
assert(countGui:IsA("BillboardGui") and countGui.AlwaysOnTop and countGui.LightInfluence == 0 and countGui.MaxDistance == 70)
assert(countFrame.AnchorPoint == Roblox.Vector2.new(0.5, 1) and countFrame.Position == Roblox.UDim2.fromScale(0.5, 1))
assert(countText.TextScaled and not countText.AutoLocalize and countText.UIStroke.StrokeSizingMode == Roblox.Enum.StrokeSizingMode.ScaledSize)
local playerGui = Instance.new("PlayerGui")
local Boundary = {
	ReplicatedStorage = rs,
	workspace = Instance.new("Folder"),
	PivotTo = function(model, pose)
		model.WorldPivot = pose
	end,
}

local function Run(View)
	local first, second, third = CFrame.new(3, 5, -8), CFrame.new(2, 5, -8), CFrame.new(4, 5, -8)
	local view = View.new(Vector3.new(8, 2, -5), playerGui, 8)
	local function close(a, b)
		return (a.Position - b.Position).Magnitude < 0.001
	end

	view:Apply({ a = { pose = first, count = 1 } }, false, 1)
	assert(#view.folder:GetChildren() == 1 and #playerGui:GetChildren() == 1, "initial stock creates one bottle and its local count GUI")
	local original = view.folder:GetChildren()[1]
	local gui = playerGui:GetChildren()[1]
	local label = gui.CountFrame.CountText
	local scale = gui.CountFrame.UIScale
	assert(close(original.WorldPivot, first) and not next(view.entering), "initial stock is placed immediately")
	local handle = original.Handle
	assert(handle.Anchored and not handle.CanQuery and not handle.CanTouch and not handle.CanCollide, "display model is visual only")
	assert(gui.Adornee == handle and label.Text == "×1", "a single potion has a count attached to its bottle")
	view:UpdateVisibility(Vector3.new(8, 2, 6))
	assert(not gui.Enabled, "count stays hidden outside the shelf reading range")
	view:UpdateVisibility(Vector3.new(8, 2, 4))
	assert(gui.Enabled, "count appears just outside pickup range")
	view:Apply({ a = { pose = first, count = 8 }, b = { pose = second, count = 2 }, c = { pose = third, count = 1 } }, true, 2)
	assert(#view.folder:GetChildren() == 3 and view.bottles.a.model == original and label.Text == "×8", "higher stock updates the same representative and shows the actual inventory")
	local b, c = view.bottles.b.model, view.bottles.c.model
	assert(close(b.WorldPivot, second + Vector3.yAxis * 0.42), "new quality begins above its display position")
	view:Step(2.1)
	assert(scale.Scale > 1, "an inventory increase pulses the quantity")
	view:Apply({ a = { pose = first, count = 1 }, b = { pose = second, count = 2 }, c = { pose = third, count = 1 } }, true, 2.1)
	assert(label.Text == "×1" and scale.Scale == 1, "an inventory decrease updates immediately")
	local interrupted = b.WorldPivot
	view:Apply({}, true, 2.1)
	assert(not next(view.entering) and close(view.departing.b.from, interrupted), "collection starts at the visible mid-deposit pose")
	view:Step(2.22)
	assert(b.Handle.LocalTransparencyModifier > 0 and b.Handle.PointLight.Brightness < 2 and label.TextTransparency > 0, "collection fades the bottle, light and count")
	view:Apply({ b = { pose = second, count = 1 } }, true, 2.22)
	assert(b.Parent == nil and c.Parent ~= nil and #playerGui:GetChildren() == 3, "a quick refill removes the departing bottle and badge for that quality")
	view:Step(2.35)
	assert(c.Parent == nil and original.Parent == nil and gui.Parent == nil and not next(view.departing), "departures release models and local count badges")
	view:Apply({ b = { pose = second, count = 3 }, c = { pose = third, count = 3 } }, true, 2.35)
	view:Apply({ b = { pose = second, count = 4 } }, false, 2.36)
	assert(close(view.bottles.b.model.WorldPivot, second) and #view.folder:GetChildren() == 1 and not next(view.entering), "resync settles current stock and clears transients")
	view:Apply({}, true, 2.4)
	view:Apply({}, false, 2.41)
	assert(not next(view.departing) and #view.folder:GetChildren() == 0 and #playerGui:GetChildren() == 0, "resync cancels an in-flight collection")
	view:Apply({ a = { pose = first, count = 1 } }, false, 2.5)
	view:Apply({}, false, 2.55)

	-- 延迟到达与在途暂扣：光迹飞行期间货架实例/增量不提前出现，抵达瞬间才显现并播落位/脉冲
	view:HoldArrival("a", 1)
	view:Apply({ a = { pose = first, count = 1 } }, true, 3.0)
	assert(#view.folder:GetChildren() == 0 and view.bottles.a == nil, "in-flight first output does not appear on shelf prematurely")
	view:ReleaseArrival("a", 1, 3.32)
	assert(#view.folder:GetChildren() == 1 and view.bottles.a ~= nil and view.entering.a == 3.32, "bottle appears with drop-in animation on arrival")
	assert(close(view.bottles.a.model.WorldPivot, first + Vector3.yAxis * 0.42), "arrived bottle starts at deposit height")
	view:Step(3.60)
	assert(view.entering.a == nil and close(view.bottles.a.model.WorldPivot, first), "arrived bottle settles onto tray")

	view:HoldArrival("a", 1)
	view:Apply({ a = { pose = first, count = 2 } }, true, 4.0)
	assert(view.bottles.a.count == 1 and view.bottles.a.label.Text == "×1" and view.pulsing.a == nil, "in-flight increment does not update count prematurely")
	view:ReleaseArrival("a", 1, 4.32)
	assert(view.bottles.a.count == 2 and view.bottles.a.label.Text == "×2" and view.pulsing.a == 4.32, "count increments and pulses when trail arrives")

	-- 飞行中途被玩家领空：清除在途暂扣，到达后绝不残留幽灵实例
	view:HoldArrival("a", 1)
	view:Apply({ a = { pose = first, count = 3 } }, true, 5.0)
	view:Apply({}, true, 5.1)
	view:ReleaseArrival("a", 1, 5.32)
	assert(view.bottles.a == nil and next(view.pendingArrivals) == nil, "collecting mid-flight clears pending arrival and leaves no ghost")
	view:Step(5.6)

	-- 全量重同步：立刻清空在途暂扣并直接落位
	view:HoldArrival("a", 1)
	view:Apply({ a = { pose = first, count = 1 } }, false, 6.0)
	assert(view.bottles.a ~= nil and next(view.pendingArrivals) == nil and view.entering.a == nil, "resync clears pending arrivals and settles stock")

	view:Destroy()
	assert(#Boundary.workspace:GetChildren() == 0 and #playerGui:GetChildren() == 0, "destroy releases the client folder and local count badges")
	print("PASS: potion shelf presentation and count lifecycle")
end

return { Boundary = Boundary, Run = Run }
