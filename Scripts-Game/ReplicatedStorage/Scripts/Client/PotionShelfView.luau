-- 药水架客户端陈列：每种品质显示一瓶，数量牌随库存和领取动画更新
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ModelTemplates = require(ReplicatedStorage.Scripts.Shared.ModelTemplates)
local Types = require(ReplicatedStorage.Scripts.Shared.GameTypes)
local VisualRules = require(ReplicatedStorage.Scripts.Shared.VisualRules)
local View = {}
View.__index = View

local DepositSeconds = 0.20
local DepositHeight = 0.42
local CollectSeconds = 0.24
local CollectLift = 0.25
local CountPulseSeconds = 0.23
local CountPulseScale = 0.15
local CountRangeMargin = 2

type Bottle = {
	model: Model,
	pose: CFrame,
	parts: { BasePart },
	lights: { [PointLight]: number },
	gui: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	scale: UIScale,
	count: number,
}
type Departure = { bottle: Bottle, from: CFrame, target: CFrame, started: number }
export type View = typeof(setmetatable({} :: {
	folder: Folder,
	pickup: Vector3,
	playerGui: PlayerGui,
	template: BillboardGui,
	countRange: number,
	near: boolean,
	bottles: { [string]: Bottle },
	rawStock: Types.PotionShelfStock,
	pendingArrivals: { [string]: number },
	entering: { [string]: number },
	pulsing: { [string]: number },
	departing: { [string]: Departure },
}, View))

function View.new(pickup: Vector3, playerGui: PlayerGui, pickupRange: number, folderName: string?): View
	local template = ReplicatedStorage.UI:WaitForChild("PotionShelfCountGui") :: BillboardGui
	local folder = Instance.new("Folder")
	folder.Name = folderName or "PotionShelfPresentation"
	folder.Parent = workspace
	return setmetatable({
		folder = folder,
		pickup = pickup,
		playerGui = playerGui,
		template = template,
		countRange = pickupRange + CountRangeMargin,
		near = false,
		bottles = {},
		rawStock = {},
		pendingArrivals = {},
		entering = {},
		pulsing = {},
		departing = {},
	}, View)
end

local function CreateBottle(self: View, quality: string, pose: CFrame, initialPose: CFrame, count: number): Bottle
	local model = ModelTemplates.WaitItem("Potion"):Clone() :: Model
	local parts: { BasePart } = {}
	local lights: { [PointLight]: number } = {}
	local qualityNum = tonumber(quality)
	model:SetAttribute("PotionQuality", qualityNum)
	VisualRules.ApplyPotionColor(model, qualityNum)
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") then
			child.Anchored = true
			child.CanCollide = false
			child.CanTouch = false
			child.CanQuery = false
			table.insert(parts, child)
		elseif child:IsA("PointLight") then
			lights[child] = child.Brightness
		end
	end
	model:PivotTo(initialPose)
	model.Parent = self.folder
	local gui = self.template:Clone()
	local frame = gui:FindFirstChild("CountFrame") :: Frame
	local label = frame:FindFirstChild("CountText") :: TextLabel
	label.Text = string.format("×%d", count)
	gui.Adornee = assert(model.PrimaryPart, "Potion is missing its primary part")
	gui.Enabled = self.near
	gui.Parent = self.playerGui
	return {
		model = model,
		pose = pose,
		parts = parts,
		lights = lights,
		gui = gui,
		label = label,
		stroke = label:FindFirstChildOfClass("UIStroke") :: UIStroke,
		scale = frame:FindFirstChildOfClass("UIScale") :: UIScale,
		count = count,
	}
end

local function DestroyBottle(bottle: Bottle): ()
	bottle.gui:Destroy()
	bottle.model:Destroy()
end

function View.UpdateVisibility(self: View, position: Vector3?): ()
	local near = position ~= nil and (position - self.pickup).Magnitude <= self.countRange
	if self.near == near then return end
	self.near = near
	for _, bottle in self.bottles do
		bottle.gui.Enabled = near
	end
	for _, departure in self.departing do
		departure.bottle.gui.Enabled = near
	end
end

local function BuildVisibleStock(self: View): Types.PotionShelfStock
	local visible: Types.PotionShelfStock = {}
	for id in self.pendingArrivals do
		if not self.rawStock[id] then
			self.pendingArrivals[id] = nil
		end
	end
	for id, entry in self.rawStock do
		local pending = self.pendingArrivals[id] or 0
		if pending > entry.count then
			pending = entry.count
			if pending > 0 then
				self.pendingArrivals[id] = pending
			else
				self.pendingArrivals[id] = nil
			end
		end
		local visibleCount = entry.count - pending
		if visibleCount > 0 then
			visible[id] = { pose = entry.pose, count = visibleCount }
		end
	end
	return visible
end

local function ApplyVisible(self: View, stock: Types.PotionShelfStock, animate: boolean, now: number): ()
	if not animate then
		for _, departure in self.departing do
			DestroyBottle(departure.bottle)
		end
		table.clear(self.departing)
		for id in self.entering do
			local bottle = self.bottles[id]
			bottle.model:PivotTo(bottle.pose)
		end
		table.clear(self.entering)
		for id in self.pulsing do
			self.bottles[id].scale.Scale = 1
		end
		table.clear(self.pulsing)
	end

	for id, bottle in self.bottles do
		if stock[id] then continue end
		self.bottles[id] = nil
		self.entering[id] = nil
		self.pulsing[id] = nil
		bottle.scale.Scale = 1
		if animate then
			local from = bottle.model:GetPivot()
			-- 保持当前层的高度收拢，避免下层瓶子穿过上层隔板。
			local target = Vector3.new(self.pickup.X, from.Position.Y + CollectLift, self.pickup.Z)
			self.departing[id] = { bottle = bottle, from = from, target = from.Rotation + target, started = now }
		else
			DestroyBottle(bottle)
		end
	end

	for id, entry in stock do
		local pose = entry.pose
		local bottle = self.bottles[id]
		for departingId, departure in self.departing do
			if departingId == id or departure.bottle.pose == pose then
				DestroyBottle(departure.bottle)
				self.departing[departingId] = nil
			end
		end
		if bottle then
			if bottle.pose ~= pose then
				self.entering[id] = nil
				bottle.pose = pose
				bottle.model:PivotTo(pose)
			end
			if bottle.count ~= entry.count then
				if animate and entry.count > bottle.count then
					self.pulsing[id] = now
				else
					self.pulsing[id] = nil
				end
				bottle.scale.Scale = 1
				bottle.count = entry.count
				bottle.label.Text = string.format("×%d", entry.count)
			end
		else
			local initialPose = if animate then pose + Vector3.yAxis * DepositHeight else pose
			self.bottles[id] = CreateBottle(self, id, pose, initialPose, entry.count)
			if animate then
				self.entering[id] = now
			end
		end
	end
end

function View.HoldArrival(self: View, quality: string, amount: number): ()
	if amount <= 0 then return end
	self.pendingArrivals[quality] = (self.pendingArrivals[quality] or 0) + amount
end

function View.ReleaseArrival(self: View, quality: string, amount: number, now: number): ()
	local pending = self.pendingArrivals[quality]
	if not pending or amount <= 0 then return end
	local remaining = pending - amount
	if remaining > 0 then
		self.pendingArrivals[quality] = remaining
	else
		self.pendingArrivals[quality] = nil
	end
	ApplyVisible(self, BuildVisibleStock(self), true, now)
end

function View.Apply(self: View, stock: Types.PotionShelfStock, animate: boolean, now: number): ()
	self.rawStock = table.clone(stock)
	if not animate then
		table.clear(self.pendingArrivals)
	end
	ApplyVisible(self, BuildVisibleStock(self), animate, now)
end

function View.Step(self: View, now: number): ()
	for id, started in self.entering do
		local bottle = self.bottles[id]
		local remaining = 1 - math.clamp((now - started) / DepositSeconds, 0, 1)
		bottle.model:PivotTo(bottle.pose + Vector3.yAxis * (DepositHeight * remaining ^ 3))
		if remaining == 0 then
			self.entering[id] = nil
		end
	end
	for id, started in self.pulsing do
		local progress = math.clamp((now - started) / CountPulseSeconds, 0, 1)
		self.bottles[id].scale.Scale = 1 + math.sin(progress * math.pi) * CountPulseScale
		if progress == 1 then
			self.pulsing[id] = nil
		end
	end
	for id, departure in self.departing do
		local progress = math.clamp((now - departure.started) / CollectSeconds, 0, 1)
		local bottle = departure.bottle
		if progress == 1 then
			DestroyBottle(bottle)
			self.departing[id] = nil
		else
			bottle.model:PivotTo(departure.from:Lerp(departure.target, 1 - (1 - progress) ^ 2))
			bottle.label.TextTransparency = progress
			bottle.stroke.Transparency = progress
			for _, part in bottle.parts do
				part.LocalTransparencyModifier = progress
			end
			for light, brightness in bottle.lights do
				light.Brightness = brightness * (1 - progress)
			end
		end
	end
end

function View.Destroy(self: View): ()
	for _, bottle in self.bottles do
		DestroyBottle(bottle)
	end
	for _, departure in self.departing do
		DestroyBottle(departure.bottle)
	end
	self.folder:Destroy()
	table.clear(self.bottles)
	table.clear(self.rawStock)
	table.clear(self.pendingArrivals)
	table.clear(self.entering)
	table.clear(self.pulsing)
	table.clear(self.departing)
end

return View
