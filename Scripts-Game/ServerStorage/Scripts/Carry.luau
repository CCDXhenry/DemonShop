-- 搬运模块：无碰撞柔性肩扛、入池与祭坛抛掷、有限惯性释放及资源回收
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Scripts.Shared.GameTypes)
local Ragdoll = require(script.Parent.Ragdoll)
local NPC = require(script.Parent.NPC)
local Scene = require(script.Parent.Scene)
local Config = require(ReplicatedStorage.Scripts.Shared.PhysicsConfig)
local GameConfig = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local ThrowArc = require(ReplicatedStorage.Scripts.Shared.ThrowArc)
local CageGeometry = require(ReplicatedStorage.Scripts.Shared.CageGeometry)
local Ground = require(script.Parent.GroundAuthority)
local PersonalRules = require(ReplicatedStorage.Scripts.Shared.PersonalUpgradeRules)
local BodyPlacementMarkers = require(ReplicatedStorage.Scripts.Shared.BodyPlacementMarkers)
local CarryLayoutRules = require(ReplicatedStorage.Scripts.Shared.CarryLayoutRules)
local Carry = {}
local random = Random.new()
local nextCarryOrder = 0
local Stack = Config.CarryStack
local Altar = Config.AltarToss
local ReferenceTorsoSize = Vector3.new(2, 1.6, 1)

local function SupportScale(support: BasePart, carryLevel: number): Vector3
	if carryLevel >= 2 and support.Parent and support.Parent.Name == "CarryBackRig" then
		return Vector3.one
	end
	return support.Size / ReferenceTorsoSize
end

local function ResolveCarrySupport(character: Model, carryLevel: number): (BasePart?, Vector3, number)
	if carryLevel >= 2 then
		local rig = character:FindFirstChild("CarryBackRig")
		if rig and rig:IsA("Model") and rig.PrimaryPart then
			return rig.PrimaryPart, Vector3.one, carryLevel
		end
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local shoulder = character:FindFirstChild("UpperTorso")
	local support = if shoulder and shoulder:IsA("BasePart")
		then shoulder
		elseif root and root:IsA("BasePart") then root
		else nil
	if not support then
		return nil, Vector3.one, 1
	end
	return support, support.Size / ReferenceTorsoSize, 1
end

local function Smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local function CarryPoseForLevel(_carryLevel: number): "Loose" | "Rack" | "Seated"
	return "Loose"
end

local function OrientationResponsivenessForLayer(carryLevel: number, layer: number): number
	if carryLevel <= 1 then
		return Config.CarryOrientationResponsiveness
	end
	return math.max(28, Config.CarryOrientationResponsiveness - math.min(math.max(0, layer), 12) * 1.8)
end

local function BuildCarryJitter(carryLevel: number, layer: number): CFrame
	return CarryLayoutRules.JitterOffset(
		carryLevel,
		layer,
		random:NextNumber(-1, 1),
		random:NextNumber(-1, 1),
		random:NextNumber(-1, 1),
		random:NextNumber(-1, 1),
		random:NextNumber(-1, 1),
		random:NextNumber(-1, 1)
	)
end

local function LiftPose(from: CFrame, support: CFrame, base: CFrame, scale: Vector3, t: number): CFrame
	local fromPoint = from.Position
	local destination = support * base
	local flightFraction = 0.80
	if t >= flightFraction then
		local v = math.clamp((t - flightFraction) / (1 - flightFraction), 0, 1)
		local pulse = math.sin(v * math.pi)
		local dip = pulse * (1 - 0.35 * v) * (Stack.SettleDepth * scale.Y)
		local nod = CFrame.Angles(pulse * math.rad(10), 0, 0)
		return CFrame.new(destination.Position - Vector3.yAxis * dip) * destination.Rotation * nod
	end
	local u = math.clamp(t / flightFraction, 0, 1)
	local flat = fromPoint:Lerp(destination.Position, u)
	local peakY = math.max(fromPoint.Y, destination.Position.Y) + 3.2 * scale.Y
	local arcLift = math.max(0, peakY - 0.5 * (fromPoint.Y + destination.Position.Y))
	local y = fromPoint.Y + (destination.Position.Y - fromPoint.Y) * u + 4 * u * (1 - u) * arcLift
	local point = Vector3.new(flat.X, y, flat.Z)
	return CFrame.new(point) * from.Rotation:Lerp(destination.Rotation, Smooth(u))
end
local function SetOwner(model: Model, owner: Player?): ()
	model:SetAttribute("PhysicsOwnerUserId", if owner then owner.UserId else nil)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then pcall(function(): () part:SetNetworkOwner(owner) end) end
	end
end
local function ClearRelease(item: Types.Item): ()
	for _, part in item.model:GetDescendants() do
		if part:IsA("BasePart") and part.CollisionGroup == Config.ReleaseGroup then
			part.CollisionGroup = Config.BodyGroup
		end
	end
	item.releaseUntil, item.releaseCharacter = nil, nil
end
function Carry.LogicalTorso(item: Types.Item): CFrame
	local slot, support = item.carrySlot, item.carrySupport
	if slot and support then
		return CarryLayoutRules.Torso(slot, support.CFrame, workspace:GetServerTimeNow())
	end
	local torso = item.model:FindFirstChild("UpperTorso")
	return if torso and torso:IsA("BasePart") then torso.CFrame else item.model:GetPivot()
end

function Carry.LogicalPivot(item: Types.Item): CFrame
	local pivot = item.model:GetPivot()
	local torso = item.model:FindFirstChild("UpperTorso")
	if item.carrySlot and torso and torso:IsA("BasePart") then
		return Carry.LogicalTorso(item) * torso.CFrame:ToObjectSpace(pivot)
	end
	return pivot
end

-- 只在拾起、换架、重排、卸货时替换快照，保留上一份增量比较基线。
function Carry.SetSlot(item: Types.Item, support: BasePart, scale: Vector3, level: number, layer: number, now: number, brute: string?, drop: Vector3?, duration: number?): boolean
	local old = item.carrySlot
	if old and (old.drop or (not drop and support == item.carrySupport and old.level == level and old.layer == layer)) then return false end
	local from = Carry.LogicalTorso(item)
	if not old then
		BodyPlacementMarkers.RestoreModel(item.model)
		Ragdoll.SetMode(item.model, "Static")
		for _, part in item.model:GetDescendants() do
			if part:IsA("BasePart") then part.CanQuery = false end
		end
	else
		item.version += 1
	end
	item.carrySupport, item.carryLevel, item.carryLayer = support, level, layer
	item.carrySlot = {
		level = level, layer = layer, brute = brute, from = from, started = now, lift = not old,
		offset = CarryLayoutRules.SlotOffset(level, layer, scale) * BuildCarryJitter(level, layer),
		duration = duration or (if old then Stack.RestackSeconds else Config.Presentation.Carry.LiftSeconds), drop = drop,
	}
	return true
end

function Carry.BeginOverflowPickup(
	item: Types.Item,
	support: BasePart,
	scale: Vector3,
	level: number,
	layer: number,
	now: number,
	holderUserId: number?,
	bruteId: string?
): number
	Carry.Detach(item, false)
	NPC.StopMotion(item)
	Carry.SetSlot(item, support, scale, level, layer, now, bruteId)
	local slot = item.carrySlot
	local duration = if slot then slot.duration else Config.Presentation.Carry.LiftSeconds
	if slot then
		slot.overflowRecycle = true
		slot.holderUserId = holderUserId
	end
	item.location = "CarryOverflow"
	item.holder = nil
	item.streetSlot = false
	item.motionState = "Carried"
	item.model:SetAttribute("MotionState", "Carried")
	local recycleAt = now + duration + 0.08
	item.carryOverflowRecycleAt = recycleAt
	item.version += 1
	return recycleAt
end

function Carry.BeginPlayerOverflowPickup(
	item: Types.Item,
	player: Player,
	carryLevel: number,
	layer: number,
	now: number
): boolean
	local character = player.Character
	if not character then
		return false
	end
	local support, scale, effectiveLevel = ResolveCarrySupport(character, carryLevel)
	if not support then
		return false
	end
	Carry.BeginOverflowPickup(item, support, scale, effectiveLevel, layer, now, player.UserId, nil)
	return true
end

function Carry.Detach(item: Types.Item, restoreTool: boolean?): ()
	if item.carrySlot then
		if item.model.Parent then
			item.model:PivotTo(Carry.LogicalPivot(item))
			for _, part in item.model:GetDescendants() do
				if part:IsA("BasePart") then
					part.CanQuery = part.Name ~= "HumanoidRootPart" and part.Name ~= "FaceShell" and part:GetAttribute("Paintable") == true
				end
			end
		end
		item.carrySlot, item.carrySupport = nil, nil
	end
	item.fall=nil
	item.poolToss=nil
	item.cageState = nil
	item.pendingCageCollide = nil
	item.carryOverflowRecycleAt = nil
	item.magnetIgnoreUntil = nil
	item.altarToss = nil
	item.paintArrival = nil
	if item.carryTween then item.carryTween:Cancel(); item.carryTween:Destroy(); item.carryTween = nil end
	if item.carryWeld then item.carryWeld:Destroy(); item.carryWeld = nil end
	if item.carryResources then
		local reference=item.carryResources:FindFirstChild("Anchor")
		if reference and reference:IsA("ObjectValue") and reference.Value then reference.Value:Destroy() end
		item.carryResources:Destroy(); item.carryResources = nil
	end
	if item.carryTarget then item.carryTarget:Destroy(); item.carryTarget = nil end
	item.carryErrorSince=nil
	item.carryLayer, item.carryLevel, item.carryTransition = nil, nil, nil
	item.carryBaseOffset,item.carryVelocity,item.carryUpdated,item.carrySway,item.carryOrder=nil,nil,nil,nil,nil
	item.carryJitter, item.carryImpactSway = nil, nil
	local contacts = item.model:FindFirstChild("CarryContacts")
	if contacts then contacts:Destroy() end
	ClearRelease(item)
	SetOwner(item.model, nil)
	local owner = item.holder
	item.holder = nil
	-- 处理白膜时保留工具栏选择。其他搬运物仍沿用原来的武器恢复逻辑。
	if item.kind == "Body" then return end
	local humanoid = owner and owner.Character and owner.Character:FindFirstChildOfClass("Humanoid")
	local backpack = owner and owner:FindFirstChild("Backpack")
	local weapon = if backpack then PersonalRules.FindWeapon(backpack) else nil
	local restore = if restoreTool == nil then true else restoreTool
	if restore and humanoid and humanoid.Health > 0 and weapon then humanoid:EquipTool(weapon) end
end
function Carry.Static(item: Types.Item, pose: CFrame, restoreTool: boolean?): ()
	Carry.Detach(item, restoreTool)
	NPC.StopMotion(item)
	item.model:SetAttribute("MotionState", "Static")
	if item.kind == "Body" then Ragdoll.SetMode(item.model, "Static") else
		for _, part in item.model:GetDescendants() do
			if part:IsA("BasePart") then part.Anchored,part.CanCollide=true,false end
		end
	end
	item.model:PivotTo(pose)
end
local function VerticalHalfExtent(frame: CFrame, size: Vector3): number
	return (math.abs(frame.RightVector.Y) * size.X + math.abs(frame.UpVector.Y) * size.Y + math.abs(frame.LookVector.Y) * size.Z) * 0.5
end
function Carry.Contain(item: Types.Item, cage: string, preserveOwner: boolean?): ()
	if item.model:GetAttribute("CageContained") == cage then return end
	Ragdoll.SetCageContained(item.model, cage)
	Ragdoll.SetThrowPhysics(item.model, false)
	if preserveOwner then return end
	SetOwner(item.model, nil)
	local damping = Config.Cage.EntryHorizontalDamping
	local maxHoriz = Config.Cage.EntryMaxHorizontalSpeed
	for _, part in item.model:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then
			local v = part.AssemblyLinearVelocity
			local flat = Vector3.new(v.X, 0, v.Z) * damping
			if flat.Magnitude > maxHoriz then
				flat = flat.Unit * maxHoriz
			end
			part.AssemblyLinearVelocity = Vector3.new(flat.X, v.Y, flat.Z)
		end
	end
end

function Carry.ReleaseIntoChute(item: Types.Item, pose: CFrame, pile: { Model }, restoreTool: boolean?): ()
	local ChuteReleaseClearance = 0.25
	local supportY = pose.Position.Y
	for _, model in pile do
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") and part.CanCollide then
				supportY = math.max(supportY, part.Position.Y + VerticalHalfExtent(part.CFrame, part.Size))
			end
		end
	end
	Carry.Static(item, pose, restoreTool)
	local frame, size = item.model:GetBoundingBox()
	local bottom = frame.Position.Y - VerticalHalfExtent(frame, size)
	item.model:PivotTo(pose + Vector3.yAxis * (supportY - bottom + ChuteReleaseClearance))
	Ragdoll.SetMode(item.model, "Loose")
	Carry.Contain(item, "Chute")
	Ragdoll.SetThrowPhysics(item.model, false)
	item.motionState = "ChutePile"
	item.model:SetAttribute("MotionState", item.motionState)
	item.cageEnteredAt = workspace:GetServerTimeNow()
	item.cageStableSince = nil
end
local function AttachBodyToSupport(
	item: Types.Item,
	support: BasePart,
	scale: Vector3,
	effectiveLevel: number,
	layer: number,
	owner: Player?,
	now: number?
): boolean
	local torso = item.model:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then
		return false
	end
	local tNow = now or workspace:GetServerTimeNow()
	if Config.ClientCarry.Enabled then
		return Carry.SetSlot(item, support, scale, effectiveLevel, layer, tNow, nil)
	end
	BodyPlacementMarkers.RestoreModel(item.model)
	local from = torso.CFrame
	local jitter = BuildCarryJitter(effectiveLevel, layer)
	item.carryJitter = jitter
	item.carryImpactSway = nil
	local offset = CarryLayoutRules.SlotOffset(effectiveLevel, layer, scale) * jitter
	local resources = Instance.new("Folder")
	resources.Name, resources.Parent = "CarryResources", item.model
	item.carryResources = resources
	local target = Instance.new("Attachment")
	target.Name, target.CFrame, target.Parent = "WhiteBodyShoulder", support.CFrame:ToObjectSpace(from), support
	item.carryTarget = target
	item.carryBaseOffset, item.carryVelocity, item.carryUpdated, item.carrySway = offset, support.AssemblyLinearVelocity, tNow, Vector2.zero
	item.carryLayer = layer
	item.carryLevel = effectiveLevel
	item.carryTransition = { kind = "Lift", from = from, started = tNow, ends = tNow + Config.Presentation.Carry.LiftSeconds }
	Ragdoll.SetMode(item.model, "Carried", owner)
	Ragdoll.SetCarryPose(item.model, CarryPoseForLevel(effectiveLevel))
	local anchor = Instance.new("Attachment")
	anchor.Name, anchor.Parent = "CarryAnchor", torso
	local reference = Instance.new("ObjectValue")
	reference.Name, reference.Value, reference.Parent = "Anchor", anchor, resources
	local align = Instance.new("AlignPosition")
	align.Attachment0, align.Attachment1 = anchor, target
	align.ApplyAtCenterOfMass, align.ReactionForceEnabled, align.RigidityEnabled = true, false, false
	align.MaxForce = math.max(torso.AssemblyMass, 1) * Config.CarryForcePerMass
	align.MaxVelocity, align.Responsiveness = Config.CarryMaxVelocity, Config.CarryResponsiveness
	align.Parent = resources
	local orientation = Instance.new("AlignOrientation")
	orientation.Attachment0, orientation.Attachment1 = anchor, target
	orientation.ReactionTorqueEnabled, orientation.RigidityEnabled = false, false
	orientation.MaxTorque = math.max(torso.AssemblyMass, 1) * Config.CarryTorquePerMass
	orientation.MaxAngularVelocity, orientation.Responsiveness = Config.CarryMaxAngularVelocity, OrientationResponsivenessForLayer(effectiveLevel, layer)
	orientation.Parent = resources
	return true
end

local function RestackItemToSupport(
	item: Types.Item,
	support: BasePart,
	scale: Vector3,
	effectiveLevel: number,
	layer: number,
	now: number
): ()
	if item.carrySlot then
		Carry.SetSlot(item, support, scale, effectiveLevel, layer, now, item.carrySlot.brute)
		return
	end
	local target = item.carryTarget
	local oldParent = target and target.Parent
	local supportChanged = target == nil or oldParent ~= support
	local currentWorldFrom: CFrame? = nil
	if supportChanged then
		local torso = item.model:FindFirstChild("UpperTorso")
		local worldFrom = if torso and torso:IsA("BasePart") then torso.CFrame else item.model:GetPivot()
		currentWorldFrom = worldFrom
		if target then
			target:Destroy()
		end
		local nextTarget = Instance.new("Attachment")
		nextTarget.Name = "WhiteBodyShoulder"
		nextTarget.CFrame = support.CFrame:ToObjectSpace(worldFrom)
		nextTarget.Parent = support
		item.carryTarget = nextTarget
		target = nextTarget
		if item.carryResources then
			for _, child in item.carryResources:GetChildren() do
				if child:IsA("AlignPosition") then
					child.Attachment1 = nextTarget
				elseif child:IsA("AlignOrientation") then
					child.Attachment1 = nextTarget
				end
			end
		end
	end
	if target and (supportChanged or item.carryLayer ~= layer or item.carryLevel ~= effectiveLevel) then
		item.carryLayer = layer
		item.carryLevel = effectiveLevel
		local jitter = item.carryJitter or BuildCarryJitter(effectiveLevel, layer)
		item.carryJitter = jitter
		item.carryBaseOffset = CarryLayoutRules.SlotOffset(effectiveLevel, layer, scale) * jitter
		if item.carryResources then
			for _, child in item.carryResources:GetChildren() do
				if child:IsA("AlignOrientation") then
					child.Responsiveness = OrientationResponsivenessForLayer(effectiveLevel, layer)
				end
			end
		end
		Ragdoll.SetCarryPose(item.model, CarryPoseForLevel(effectiveLevel))
		local previous = item.carryTransition
		if previous and previous.kind == "Lift" and now < previous.ends then
			local liftFrom = if currentWorldFrom then currentWorldFrom else support.CFrame * target.CFrame
			item.carryTransition = {
				kind = "Lift",
				from = liftFrom,
				started = now,
				ends = math.max(previous.ends, now + Stack.RestackSeconds),
			}
		else
			item.carryTransition = { kind = "Restack", from = target.CFrame, started = now, ends = now + Stack.RestackSeconds }
		end
		item.carryErrorSince = nil
	end
end

local function UpdateCarriedSupportPose(item: Types.Item, support: BasePart, target: Attachment, torso: BasePart, now: number, supportVelocity: Vector3): ()
	local base = item.carryBaseOffset
	if base and not item.carryTransition then
		local dt = math.clamp(now - (item.carryUpdated or now), .01, .2)
		local acceleration = support.CFrame:VectorToObjectSpace((supportVelocity - (item.carryVelocity or supportVelocity)) / dt)
		local layerScale = math.min(1 + (item.carryLayer or 0) * Stack.SwayPerLayer, Stack.SwayMaximumScale)
		local toolSwayScale = if (item.carryLevel or 1) >= 2 then Config.CarryToolSwayScale else 1
		local limit = Config.CarrySwayRadians * layerScale * toolSwayScale
		local amount = Config.CarrySwayAccelerationScale * layerScale * toolSwayScale
		local desired = Vector2.new(math.clamp(acceleration.Z * amount, -limit, limit), math.clamp(-acceleration.X * amount, -limit, limit))
		local sway = (item.carrySway or Vector2.zero):Lerp(desired, 1 - math.exp(-Config.CarrySwayResponse * dt))
		local impact = item.carryImpactSway
		if impact then
			impact *= math.exp(-Config.CarryImpactDecay * dt)
			if impact.Magnitude < 1e-3 then
				impact = nil
			end
			item.carryImpactSway = impact
		end
		local totalSway = sway + (impact or Vector2.zero)
		target.CFrame = base * CFrame.Angles(totalSway.X, 0, totalSway.Y)
		item.carrySway, item.carryVelocity, item.carryUpdated = sway, supportVelocity, now
	end
	local targetWorld = support.CFrame * target.CFrame
	if (torso.CFrame.Position - targetWorld.Position).Magnitude > 12 then
		-- 极端脱节（如传送或过门切换）时无痕复位回目标槽位。
		local since = item.carryErrorSince or now
		item.carryErrorSince = since
		if now - since >= 0.5 then
			item.carryErrorSince = nil
			item.model:PivotTo(targetWorld * torso.CFrame:ToObjectSpace(item.model:GetPivot()))
			for _, part in item.model:GetDescendants() do
				if part:IsA("BasePart") and not part.Anchored then
					part.AssemblyLinearVelocity = Vector3.zero
					part.AssemblyAngularVelocity = Vector3.zero
				end
			end
		end
	else
		item.carryErrorSince = nil
	end
end

function Carry.Take(item: Types.Item, player: Player, bodyLayer: number?, carryLevel: number?): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local primary = item.model.PrimaryPart
	if not character or not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 or not primary then return false end
	local torso = item.model:FindFirstChild("UpperTorso")
	if item.kind == "Body" and (not torso or not torso:IsA("BasePart")) then return false end
	Carry.Detach(item)
	NPC.StopMotion(item)
	if item.kind == "Body" then
		local support, scale, effectiveLevel = ResolveCarrySupport(character, carryLevel or 1)
		if not support then return false end
		if not AttachBodyToSupport(item, support, scale, effectiveLevel, bodyLayer or 0, player) then
			return false
		end
	else
		item.model:PivotTo(root.CFrame*CFrame.new(1,-.1,-1.3))
		for _, part in item.model:GetDescendants() do
			if part:IsA("BasePart") then part.Anchored,part.CanCollide,part.CanTouch,part.Massless=false,false,false,true end
		end
		local weld=Instance.new("Weld")
		weld.Name,weld.Part0,weld.Part1="CarryWeld",root,primary
		weld.C0,weld.Parent=root.CFrame:ToObjectSpace(primary.CFrame),primary
		item.carryWeld=weld
	end
	if item.kind == "Body" then
		nextCarryOrder += 1
		item.carryOrder = nextCarryOrder
	else
		humanoid:UnequipTools()
	end
	item.holder,item.location,item.motionState=player,"Carried","Carried"
	item.model:SetAttribute("MotionState","Carried")
	item.streetSlot=false
	item.version+=1
	return true
end

function Carry.TakeBySupport(item: Types.Item, support: BasePart, scale: Vector3, carryLevel: number, bodyLayer: number, now: number?): boolean
	if item.kind ~= "Body" or item.model.Parent == nil or item.model.PrimaryPart == nil then
		return false
	end
	local torso = item.model:FindFirstChild("UpperTorso")
	if not torso or not torso:IsA("BasePart") then
		return false
	end
	Carry.Detach(item, false)
	NPC.StopMotion(item)
	if not AttachBodyToSupport(item, support, scale, carryLevel, bodyLayer, nil, now) then
		return false
	end
	nextCarryOrder += 1
	item.carryOrder = nextCarryOrder
	item.holder = nil
	item.location = "BruteCarried"
	item.motionState = "Carried"
	item.model:SetAttribute("MotionState", "Carried")
	item.streetSlot = false
	item.version += 1
	return true
end

function Carry.Restack(items: { Types.Item }, carryLevel: number?): ()
	local now = workspace:GetServerTimeNow()
	for index, item in items do
		local requestedLevel = carryLevel or item.carryLevel or 1
		local target = item.carryTarget
		local oldParent = target and target.Parent
		local support: BasePart? = nil
		local scale = Vector3.one
		local effectiveLevel = requestedLevel
		if item.holder and item.holder.Character then
			support, scale, effectiveLevel = ResolveCarrySupport(item.holder.Character, requestedLevel)
		elseif oldParent and oldParent:IsA("BasePart") then
			support = oldParent
			scale = SupportScale(oldParent, requestedLevel)
		end
		if support then
			RestackItemToSupport(item, support, scale, effectiveLevel, index - 1, now)
		end
	end
end

function Carry.RestackForSupport(items: { Types.Item }, support: BasePart, scale: Vector3, carryLevel: number, now: number?): ()
	local tNow = now or workspace:GetServerTimeNow()
	for index, item in items do
		RestackItemToSupport(item, support, scale, carryLevel, index - 1, tNow)
	end
end

function Carry.UpdateSupport(item: Types.Item, now: number, supportVelocity: Vector3): ()
	if item.carryTransition then
		Carry.AdvanceTransition(item, now)
		return
	end
	local target = item.carryTarget
	local support = target and target.Parent
	local torso = item.model:FindFirstChild("UpperTorso")
	if target and support and support:IsA("BasePart") and torso and torso:IsA("BasePart") then
		UpdateCarriedSupportPose(item, support, target, torso, now, supportVelocity)
	end
end

function Carry.AdvanceTransition(item: Types.Item, now: number): ()
	local transition = item.carryTransition
	local target = item.carryTarget
	local support = target and target.Parent
	local base = item.carryBaseOffset
	if not transition or not target or not support or not support:IsA("BasePart") or not base then return end
	local progress = math.clamp((now - transition.started) / (transition.ends - transition.started), 0, 1)
	if progress >= 1 then
		target.CFrame = base
		if transition.kind == "Lift" then
			item.carryImpactSway = Vector2.new(
				Config.CarryImpactSwayRadians * random:NextNumber(0.55, 1.0),
				Config.CarryImpactSwayRadians * random:NextNumber(-0.85, 0.85)
			)
		end
		item.carryTransition, item.carryErrorSince = nil, nil
		item.carrySway, item.carryVelocity, item.carryUpdated = Vector2.zero, support.AssemblyLinearVelocity, now
	elseif transition.kind == "Lift" then
		local frame = LiftPose(transition.from, support.CFrame, base, SupportScale(support, item.carryLevel or 1), progress)
		target.CFrame = support.CFrame:ToObjectSpace(frame)
	else
		target.CFrame = transition.from:Lerp(base, Smooth(progress))
	end
end
local function ReleaseContacts(item: Types.Item, character: Model): ()
	for _, body in item.model:GetDescendants() do
		if body:IsA("BasePart") and body.CollisionGroup == Config.BodyGroup then
			body.CollisionGroup = Config.ReleaseGroup
		end
	end
	item.releaseCharacter = character
	item.releaseUntil = workspace:GetServerTimeNow() + Config.ReleaseGraceSeconds
end
local function IsOverlayPart(part: BasePart): boolean
	return part.Name == "FaceShell" or part:GetAttribute("PrototypeMesh") == true
end
local function SetFlightCollision(model: Model, enabled: boolean): ()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and not IsOverlayPart(part) then
			part.CanCollide = enabled
			part.CanTouch = enabled
		end
	end
end
local function FreezePose(item: Types.Item, collision: boolean): ()
	NPC.StopMotion(item)
	local model = item.model
	if model:GetAttribute("CageContained") then Ragdoll.SetCageContained(model, nil) end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0
	end
	for _, inst in model:GetDescendants() do
		if inst:IsA("Motor6D") and inst.Name ~= "Root" and inst.Name ~= "RootJoint" then
			inst.Enabled = false
		elseif inst:IsA("BallSocketConstraint") then
			inst.Enabled = false
		elseif inst:IsA("BasePart") then
			inst.AssemblyLinearVelocity = Vector3.zero
			inst.AssemblyAngularVelocity = Vector3.zero
			inst.Anchored = true
			local collide = collision and inst.Name ~= "HumanoidRootPart" and not IsOverlayPart(inst)
			inst.CanCollide = collide
			inst.CanTouch = collide
		end
	end
end
local function AnchorAltarBody(item: Types.Item): ()
	item.poolToss = nil
	item.altarToss = nil
	FreezePose(item, false)
	local model = item.model
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanQuery = false
			part.Transparency = 1
		end
	end
	model:SetAttribute("PhysicsMode", "AltarAnchored")
	model:SetAttribute("MotionState", "Altar")
	item.motionState = "Altar"
	item.version += 1
end
local function ReleasePool(item: Types.Item, preserveOwner: boolean?): ()
	item.poolToss = nil
	SetFlightCollision(item.model, true)
	Carry.Contain(item, "Pool", preserveOwner)
	item.location = "Pool"
	item.stage = "Unpainted"
	item.streetSlot = false
	item.motionState = "Pool"
	item.model:SetAttribute("PhysicsMode", "Loose")
	item.model:SetAttribute("MotionState", "Pool")
	item.cageEnteredAt = workspace:GetServerTimeNow()
	item.cageStableSince = nil
	item.version += 1
end
local function ReleaseChute(item: Types.Item, preserveOwner: boolean?): ()
	item.poolToss = nil
	SetFlightCollision(item.model, true)
	Carry.Contain(item, "Chute", preserveOwner)
	local now = workspace:GetServerTimeNow()
	item.location = "Chute"
	item.stage = "Unpainted"
	item.streetSlot = false
	item.motionState = "ChutePile"
	item.model:SetAttribute("PhysicsMode", "Loose")
	item.model:SetAttribute("MotionState", "ChutePile")
	item.cageEnteredAt = now
	item.cageStableSince = nil
	item.chuteEnteredAt = now
	item.chuteSettledSince = nil
	item.chuteRecoverAt = now + GameConfig.Automation.Line.ChuteDwellSeconds
	item.version += 1
end
function Carry.BeginToss(item: Types.Item, target: CFrame, thrower: Player?, restoreTool: boolean?, kind: ("Pool" | "Chute")?): boolean
	-- 落点由调用方给定，不读取镜头或角色朝向。飞行由抛掷客户端持有物理所有权。
	-- 没有抛掷者时放到落点并返回 true，由调用方交回活物理状态。
	local character = thrower and thrower.Character
	local from = Carry.LogicalPivot(item)
	Carry.Detach(item, restoreTool)
	NPC.StopMotion(item)
	if not thrower then
		item.model:PivotTo(target)
		return true
	end
	Ragdoll.SetMode(item.model, "Loose", thrower)
	SetFlightCollision(item.model, false)
	for _, part in item.model:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
		end
	end
	if character then ReleaseContacts(item, character) end
	local tossKind: "Pool" | "Chute" = if kind == "Chute" then "Chute" else "Pool"
	item.poolToss = { kind = tossKind, from = from, target = target, started = workspace:GetServerTimeNow(), owner = thrower.UserId }
	item.motionState = "PoolToss"
	item.model:SetAttribute("MotionState", "PoolToss")
	return false
end
function Carry.TossIntoPool(item: Types.Item, restoreTool: boolean?, target: CFrame?): ()
	local owner = item.holder
	local dropTarget = target or Scene.PoolDropTarget(random)
	if Carry.BeginToss(item, dropTarget, owner, restoreTool, "Pool") then
		Ragdoll.SetMode(item.model, "Loose")
		ReleasePool(item, false)
	end
end
function Carry.TossIntoChute(item: Types.Item, restoreTool: boolean?, target: CFrame?): ()
	local owner = item.holder
	local dropTarget = target or Scene.ChuteDropTarget(random, nil, nil, true)
	if Carry.BeginToss(item, dropTarget, owner, restoreTool, "Chute") then
		Ragdoll.SetMode(item.model, "Loose")
		ReleaseChute(item, false)
	end
end
function Carry.SleepInCage(item: Types.Item, cage: string): ()
	if item.kind ~= "Body" or item.model.Parent == nil then return end
	local model = item.model
	local floor = Scene.CageFloor(cage)
	if floor then
		CageGeometry.ApplySoftBounceToModel(model, floor.CFrame, floor.Size, Scene.CageInset(cage))
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0
	end
	for _, inst in model:GetDescendants() do
		if inst:IsA("Motor6D") and inst.Name ~= "Root" and inst.Name ~= "RootJoint" then
			inst.Enabled = false
		elseif inst:IsA("AnimationConstraint") then
			local rootJoint = inst.Name == "Root" or inst.Name == "RootJoint"
			inst.Enabled = true
			inst.IsKinematic = true
			inst.MaxTorque = if rootJoint then 3000 else 0
			inst.MaxForce = 0
		elseif inst:IsA("BallSocketConstraint") then
			inst.Enabled = false
		elseif inst:IsA("BasePart") then
			inst.AssemblyLinearVelocity = Vector3.zero
			inst.AssemblyAngularVelocity = Vector3.zero
			inst.Anchored = true
			inst.CollisionGroup = Config.CageContainedGroup
			local activePart = inst.Name ~= "HumanoidRootPart" and not IsOverlayPart(inst)
			inst.CanCollide = activePart
			inst.CanTouch = activePart
			inst.CanQuery = activePart and inst:GetAttribute("Paintable") == true
		end
	end
	SetOwner(model, nil)
	model:SetAttribute("CageContained", cage)
	model:SetAttribute("PhysicsMode", "CageSleep")
	item.cageStableSince = nil
end
function Carry.WakeInCage(item: Types.Item, cage: string, now: number): ()
	if item.kind ~= "Body" or item.model.Parent == nil then return end
	local model = item.model
	if model:GetAttribute("PhysicsMode") ~= "CageSleep" then return end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		humanoid.WalkSpeed = 0
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	end
	for _, inst in model:GetDescendants() do
		if inst:IsA("Motor6D") then
			inst.Enabled = inst.Name == "Root" or inst.Name == "RootJoint"
		elseif inst:IsA("AnimationConstraint") then
			local rootJoint = inst.Name == "Root" or inst.Name == "RootJoint"
			inst.Enabled = true
			inst.IsKinematic = rootJoint
			inst.MaxTorque = if rootJoint then 3000 else 0
			inst.MaxForce = 0
		elseif inst:IsA("BallSocketConstraint") then
			inst.Enabled = true
		elseif inst:IsA("BasePart") then
			inst.Anchored = false
			inst.AssemblyLinearVelocity = Vector3.zero
			inst.AssemblyAngularVelocity = Vector3.zero
			local isOverlay = IsOverlayPart(inst)
			local activePart = inst.Name ~= "HumanoidRootPart" and not isOverlay
			inst.CanCollide = activePart
			inst.CanTouch = activePart
			inst.CanQuery = activePart and inst:GetAttribute("Paintable") == true
			inst.Massless = isOverlay
		end
	end
	Ragdoll.SetCageContained(model, cage)
	Ragdoll.SetThrowPhysics(model, false)
	SetOwner(model, nil)
	model:SetAttribute("PhysicsMode", "Loose")
	item.cageEnteredAt = now
	item.cageStableSince = nil
end
function Carry.RecoverInCage(item: Types.Item, cage: string, target: CFrame, now: number): ()
	if item.kind ~= "Body" or item.model.Parent == nil then return end
	item.poolToss = nil
	item.fall = nil
	NPC.StopMotion(item)
	Ragdoll.SetMode(item.model, "Loose")
	for _, part in item.model:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
		end
	end
	item.model:PivotTo(target)
	Carry.Contain(item, cage, false)
	local motion = if cage == "Chute" then "ChutePile" else "Pool"
	item.location = cage
	item.motionState = motion
	item.model:SetAttribute("PhysicsMode", "Loose")
	item.model:SetAttribute("MotionState", motion)
	item.cageEnteredAt = now
	item.cageStableSince = nil
	item.version += 1
end
local function BodyTorso(model: Model): BasePart?
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return model.PrimaryPart
end
local function SafeManualRelease(model: Model, character: Model?, forward: Vector3): CFrame
	local torso = BodyTorso(model)
	local current = if torso then torso.CFrame else model:GetPivot()
	if not character then
		return current
	end
	local anchor = character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart")
	if not anchor or not anchor:IsA("BasePart") then
		return current
	end
	local cast = RaycastParams.new()
	cast.FilterType = Enum.RaycastFilterType.Include
	cast.FilterDescendantsInstances = { Scene.District, workspace.Terrain }
	cast.RespectCanCollide = true
	cast.CollisionGroup = Config.BodyGroup
	local origin = anchor.Position
	local delta = current.Position - origin
	if delta.Magnitude > 0.05 then
		local hit = workspace:Raycast(origin, delta, cast)
		if hit then
			local safePoint = hit.Position - delta.Unit * math.min(0.85, delta.Magnitude * 0.5)
			model:PivotTo(model:GetPivot() + (safePoint - current.Position))
			return if torso then torso.CFrame else model:GetPivot()
		end
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = cast.FilterDescendantsInstances
	overlap.RespectCanCollide = true
	overlap.CollisionGroup = Config.BodyGroup
	overlap.MaxParts = 1
	if torso and #workspace:GetPartsInPart(torso, overlap) > 0 then
		local fallback = origin + ThrowArc.Horizontal(forward, anchor.CFrame.LookVector) * 0.85 + Vector3.yAxis * 0.5
		if workspace:Raycast(origin, fallback - origin, cast) then
			fallback = origin + Vector3.yAxis * 0.5
		end
		model:PivotTo(model:GetPivot() + (fallback - torso.Position))
		return torso.CFrame
	end
	return current
end
function Carry.BeginManualToss(item: Types.Item, _from: CFrame, velocity: Vector3, duration: number, target: CFrame, thrower: Player, restoreTool: boolean, _chuteDropFrom: Vector3?, _contact: Vector3?, canEnterChute: boolean?): ()
	local character = thrower.Character
	Carry.Detach(item, restoreTool)
	NPC.StopMotion(item)
	local releasePose = SafeManualRelease(item.model, character, velocity)
	Ragdoll.SetMode(item.model, "Loose", thrower)
	Ragdoll.SetThrowPhysics(item.model, true)
	if character then
		ReleaseContacts(item, character)
	end
	local manual = Config.ManualThrow
	local flat = ThrowArc.Horizontal(velocity, Vector3.zAxis)
	-- 右手系下 Look×Up 为右方，绕左向轴（Up×Look）正角速度使上半身向前滚翻。
	local pitchAxis = Vector3.yAxis:Cross(flat)
	local pitchSpeed = random:NextNumber(manual.PitchSpinMin, manual.PitchSpinMax)
	local sideLimit = manual.SideSpinMax
	local sideSpin = Vector3.new(
		random:NextNumber(-sideLimit, sideLimit),
		random:NextNumber(-sideLimit, sideLimit),
		random:NextNumber(-sideLimit, sideLimit)
	)
	local spin = pitchAxis * pitchSpeed + sideSpin
	for _, part in item.model:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then
			part.AssemblyLinearVelocity = velocity
			part.AssemblyAngularVelocity = spin
		end
	end
	item.location = "Thrown"
	item.streetSlot = false
	item.version += 1
	item.motionState = "ManualToss"
	item.model:SetAttribute("MotionState", "ManualToss")
	item.poolToss = {
		kind = "Manual",
		from = releasePose,
		target = target,
		started = workspace:GetServerTimeNow(),
		owner = thrower.UserId,
		velocity = velocity,
		duration = duration,
		spin = spin,
		canEnterChute = canEnterChute == true,
	}
end
function Carry.FinishPool(item: Types.Item): ()
	item.fall = nil
	item.poolToss = nil
	if item.model:GetAttribute("PhysicsMode") ~= "Loose" then
		Ragdoll.SetMode(item.model, "Loose")
	end
	Carry.Contain(item, "Pool", true)
	item.location = "Pool"
	item.stage = "Unpainted"
	item.streetSlot = false
	item.motionState = "Pool"
	item.model:SetAttribute("PhysicsMode", "Loose")
	item.model:SetAttribute("MotionState", "Pool")
	item.cageEnteredAt = workspace:GetServerTimeNow()
	item.cageStableSince = nil
	item.version += 1
end
function Carry.FinishChute(item: Types.Item): ()
	item.fall = nil
	item.poolToss = nil
	if item.model:GetAttribute("PhysicsMode") ~= "Loose" then
		Ragdoll.SetMode(item.model, "Loose")
	end
	Carry.Contain(item, "Chute", true)
	item.location = "Chute"
	item.stage = "Unpainted"
	item.streetSlot = false
	item.motionState = "ChutePile"
	item.model:SetAttribute("PhysicsMode", "Loose")
	item.model:SetAttribute("MotionState", "ChutePile")
	item.cageEnteredAt = workspace:GetServerTimeNow()
	item.cageStableSince = nil
	item.version += 1
end
function Carry.FinishGround(item: Types.Item, keepCage: boolean?): ()
	item.fall = nil
	item.poolToss = nil
	if item.model:GetAttribute("PhysicsMode") ~= "Loose" then
		Ragdoll.SetMode(item.model, "Loose")
	end
	if not keepCage and item.model:GetAttribute("CageContained") then Ragdoll.SetCageContained(item.model, nil) end
	Ragdoll.SetThrowPhysics(item.model, false)
	SetOwner(item.model, nil)
	item.location = "Ground"
	item.motionState = "Down"
	item.model:SetAttribute("PhysicsMode", "Loose")
	item.model:SetAttribute("MotionState", "Down")
	item.version += 1
end
local function AdvanceToss(item: Types.Item, now: number, release: (Types.Item, boolean?) -> (), onSettled: ((Types.Item) -> ())?): boolean
	local toss = item.poolToss
	if not toss or item.model.Parent == nil then
		item.poolToss = nil
		return false
	end
	local isChute = toss.kind == "Chute"
	local flight = Config.PoolTossSeconds
	local flightDone = now >= toss.started + flight
	local player = Players:GetPlayerByUserId(toss.owner)
	if not player then
		local fallbackTarget = if isChute then Scene.ChuteDropTarget(random, nil, nil, false) else toss.target
		item.model:PivotTo(fallbackTarget)
		Ragdoll.SetMode(item.model, "Loose")
		if onSettled then
			onSettled(item)
		else
			release(item, false)
		end
		return true
	end
	if not flightDone then return false end
	local torso = BodyTorso(item.model)
	if isChute then
		if not toss.collision then
			toss.collision = true
			SetFlightCollision(item.model, true)
			Ragdoll.SetThrowPhysics(item.model, false)
			for _, part in item.model:GetDescendants() do
				if part:IsA("BasePart") and not part.Anchored then
					local v = part.AssemblyLinearVelocity
					part.AssemblyLinearVelocity = Vector3.new(0, math.min(v.Y, -Config.PoolDropSpeed), 0)
				end
			end
		end
		local inChute = torso ~= nil and (Scene.ChuteLandingContains(torso.Position) or Scene.CageAt(torso.Position, true) == "Chute")
		if inChute then
			release(item, true)
			return true
		end
		if now >= toss.started + flight + Config.PoolSettleSeconds then
			item.model:PivotTo(Scene.ChuteDropTarget(random, nil, nil, false))
			Ragdoll.SetMode(item.model, "Loose")
			release(item, false)
			return true
		end
		return false
	end
	if not torso or not Scene.PoolBasinContains(torso.Position) then
		-- 客户端的最后一帧可能晚于服务器。等待交接，超时后使用既定存入落点。
		if now < toss.started + flight + Config.ReleaseGraceSeconds then return false end
		item.model:PivotTo(toss.target)
		Ragdoll.SetMode(item.model, "Loose")
		if onSettled then
			onSettled(item)
		else
			release(item, false)
		end
		return true
	end
	if onSettled then
		onSettled(item)
	else
		release(item, true)
	end
	return true
end
function Carry.BeginKinematicCageToss(
	item: Types.Item,
	cage: "Pool" | "Chute",
	from: CFrame,
	targetSlot: CFrame,
	duration: number,
	ownerUserId: number,
	poseSeed: number,
	overflowRecycle: boolean,
	segments: { Types.TossSegment }?,
	locationOverride: string?,
	restoreTool: boolean?,
	floorTopY: number?,
	chuteDropFrom: Vector3?
): ()
	Carry.Detach(item, restoreTool)
	NPC.StopMotion(item)
	local now = workspace:GetServerTimeNow()
	local span = math.max(0, duration)
	local arriveAt = now + span
	item.model:PivotTo(targetSlot)
	Ragdoll.SetCageStatic(item.model, cage, false, false)
	item.cageState = {
		cage = cage,
		slotCFrame = targetSlot,
		poseSeed = poseSeed,
		arriveAt = arriveAt,
		floorTopY = floorTopY,
		preservePose = false,
		overflowRecycle = overflowRecycle,
		recycleAt = if overflowRecycle then arriveAt + Config.CageStack.OverflowRecycleDelay else nil,
	}
	item.pendingCageCollide = not overflowRecycle
	local loc = locationOverride or cage
	local motion = if loc == "Thrown" then "ManualToss" elseif cage == "Chute" then "ChutePile" else "Pool"
	item.location = loc
	item.stage = "Unpainted"
	item.streetSlot = false
	item.motionState = motion
	item.model:SetAttribute("MotionState", motion)
	item.cageEnteredAt = arriveAt
	item.cageStableSince = nil
	if cage == "Chute" then
		item.chuteEnteredAt = arriveAt
		item.chuteSettledSince = nil
		item.chuteRecoverAt = arriveAt + GameConfig.Automation.Line.ChuteDwellSeconds
	end
	if span > 0 then
		item.poolToss = {
			kind = if loc == "Thrown" then "Manual" else cage,
			kinematic = true,
			from = from,
			target = targetSlot,
			started = now,
			owner = ownerUserId,
			duration = span,
			chuteDropFrom = chuteDropFrom,
			segments = segments,
			arriveAt = arriveAt,
			destKind = cage,
			poseSeed = poseSeed,
			overflowRecycle = overflowRecycle,
		}
	else
		item.poolToss = nil
	end
	item.version += 1
end

function Carry.FreezeManualCageBody(
	item: Types.Item,
	cage: "Pool" | "Chute",
	poseSeed: number,
	floorTopY: number,
	overflowRecycle: boolean
): ()
	item.fall = nil
	item.poolToss = nil
	ClearRelease(item)
	SetOwner(item.model, nil)
	NPC.StopMotion(item)
	local now = workspace:GetServerTimeNow()
	Ragdoll.SetCageStatic(item.model, cage, false, true)
	local okPivot, pivot = pcall(function(): CFrame
		return item.model:GetPivot()
	end)
	local primary = item.model.PrimaryPart
	local slotPose = if okPivot then pivot elseif primary then primary.CFrame else CFrame.identity
	item.cageState = {
		cage = cage,
		slotCFrame = slotPose,
		poseSeed = poseSeed,
		arriveAt = now,
		floorTopY = floorTopY,
		preservePose = true,
		overflowRecycle = overflowRecycle,
		recycleAt = if overflowRecycle then now + Config.CageStack.OverflowRecycleDelay else nil,
	}
	item.pendingCageCollide = not overflowRecycle
	local motion = if cage == "Chute" then "ChutePile" else "Pool"
	item.location = cage
	item.stage = "Unpainted"
	item.streetSlot = false
	item.motionState = motion
	item.model:SetAttribute("MotionState", motion)
	item.cageEnteredAt = now
	item.cageStableSince = nil
	if cage == "Chute" then
		item.chuteEnteredAt = now
		item.chuteSettledSince = nil
		item.chuteRecoverAt = now + GameConfig.Automation.Line.ChuteDwellSeconds
	end
	item.version += 1
end

function Carry.AdvancePoolToss(item: Types.Item, now: number): boolean
	local toss = item.poolToss
	if toss and toss.kinematic then
		local arriveAt = toss.arriveAt or (toss.started + (toss.duration or Config.PoolTossSeconds))
		if now < arriveAt then
			return false
		end
		item.poolToss = nil
		item.version += 1
		return true
	end
	if toss and toss.kind == "Chute" then
		return AdvanceToss(item, now, ReleaseChute)
	end
	return AdvanceToss(item, now, ReleasePool)
end
local groundProbeCast: RaycastParams? = nil

local function GetGroundProbeCast(): RaycastParams
	if not groundProbeCast then
		local cast = RaycastParams.new()
		cast.FilterType = Enum.RaycastFilterType.Include
		cast.FilterDescendantsInstances = { Scene.District, workspace.Terrain }
		cast.RespectCanCollide = true
		groundProbeCast = cast
	end
	return groundProbeCast :: RaycastParams
end
function Carry.AdvanceManualToss(item: Types.Item, now: number, onSettled: (Types.Item) -> (), chuteUnlocked: boolean?): boolean
	local toss = item.poolToss
	if not toss or toss.kind ~= "Manual" then return false end
	if toss.kinematic then
		if not item.model.Parent then
			item.poolToss = nil
			return false
		end
		local arriveAt = toss.arriveAt or (toss.started + (toss.duration or 0))
		if now >= arriveAt then
			onSettled(item)
			return true
		end
		return false
	end
	if not item.model.Parent then
		item.poolToss = nil
		return false
	end
	local manual = Config.ManualThrow
	Ragdoll.LimitVelocity(item.model, manual.MaxFlightLinearSpeed, manual.MaxFlightAngularSpeed)
	local torso = BodyTorso(item.model)
	if not torso then
		onSettled(item)
		return true
	end
	local elapsed = math.max(0, now - toss.started)
	local pos = torso.Position
	local cage = item.model:GetAttribute("CageContained") :: string?
	if not cage then
		local allowChute = chuteUnlocked == true and toss.canEnterChute == true
		cage = Scene.CageAt(pos, allowChute)
		if cage then
			local hasOwner = Players:GetPlayerByUserId(toss.owner) ~= nil
			Carry.Contain(item, cage, hasOwner)
		end
	end
	if cage and Players:GetPlayerByUserId(toss.owner) == nil then
		if Scene.IsSoftCageEnabled and Scene.CageFloor and Scene.CageInset and Scene.IsSoftCageEnabled(cage) then
			local floor = Scene.CageFloor(cage)
			if floor then
				CageGeometry.ApplySoftBounceToModel(item.model, floor.CFrame, floor.Size, Scene.CageInset(cage))
				pos = torso.Position
			end
		end
	end
	-- 快速通道落料垫：纯自然抛物线落入 FastChuteLanding 并减速稳定后才收纳。
	if toss.canEnterChute and Scene.ChuteLandingContains(pos) and torso.AssemblyLinearVelocity.Magnitude <= manual.PoolSettleSpeed then
		toss.chuteStableSince = toss.chuteStableSince or now
		if now - (toss.chuteStableSince :: number) >= manual.PoolStableSeconds then
			onSettled(item)
			return true
		end
	else
		toss.chuteStableSince = nil
	end
	-- 严格存放池：仅在真正落入池底盆内并减速稳定后才收纳。
	if item.stage ~= "Painted" and Scene.PoolBasinContains(pos) and torso.AssemblyLinearVelocity.Magnitude <= manual.PoolSettleSpeed then
		toss.poolStableSince = toss.poolStableSince or now
		if now - (toss.poolStableSince :: number) >= manual.PoolStableSeconds then
			onSettled(item)
			return true
		end
	else
		toss.poolStableSince = nil
	end
	-- 普通地面：仅在真正近地贴合且速度匹配地面状态时累计触地计时，重新悬空立即清零。
	if elapsed >= manual.MinGroundCheckSeconds then
		local hit = workspace:Raycast(pos, -Vector3.yAxis * manual.GroundProbeStuds, GetGroundProbeCast())
		local velocity = torso.AssemblyLinearVelocity
		local speed = velocity.Magnitude
		local onFloor = hit ~= nil and hit.Normal.Y > 0.5 and velocity.Y <= 2.0 and velocity.Y >= -12.0
		if onFloor or speed <= manual.GroundSlowSpeed then
			toss.groundedAt = toss.groundedAt or now
		else
			toss.groundedAt = nil
		end
	else
		toss.groundedAt = nil
	end
	if (toss.groundedAt and now - toss.groundedAt >= manual.GroundPickupDelaySeconds)
		or (not cage and elapsed >= manual.MaxFlightSeconds)
		or (cage ~= nil and elapsed >= manual.MaxFlightSeconds + Config.Cage.SoftBounceSettleGrace)
		or pos.Y < -35
	then
		onSettled(item)
		return true
	end
	return false
end
local function AltarRestOffset(part: BasePart, model: Model, pivot: CFrame): CFrame
	if part == model.PrimaryPart then return CFrame.identity end
	local rest = part:GetAttribute("RestPose")
	return if typeof(rest) == "CFrame" then rest else pivot:ToObjectSpace(part.CFrame)
end

local function MatchPaintedHeading(model: Model, from: CFrame, rest: CFrame): CFrame
	local paintedAxis, intakeAxis = from.UpVector, rest.UpVector
	local head = model:FindFirstChild("Head")
	local leftFoot = model:FindFirstChild("LeftFoot")
	local rightFoot = model:FindFirstChild("RightFoot")
	if head and head:IsA("BasePart") and leftFoot and leftFoot:IsA("BasePart") and rightFoot and rightFoot:IsA("BasePart") then
		paintedAxis = head.CFrame.Position - (leftFoot.CFrame.Position + rightFoot.CFrame.Position) * 0.5
		local headOffset = AltarRestOffset(head, model, from).Position
		local feetOffset = (AltarRestOffset(leftFoot, model, from).Position + AltarRestOffset(rightFoot, model, from).Position) * 0.5
		intakeAxis = rest:VectorToWorldSpace(headOffset - feetOffset)
	end
	local paintedHeading = Vector3.new(paintedAxis.X, 0, paintedAxis.Z)
	local intakeHeading = Vector3.new(intakeAxis.X, 0, intakeAxis.Z)
	if paintedHeading.Magnitude < 1e-4 or intakeHeading.Magnitude < 1e-4 then return rest end
	local yaw = math.atan2(intakeHeading:Cross(paintedHeading).Y, intakeHeading:Dot(paintedHeading))
	return CFrame.Angles(0, yaw, 0) * rest.Rotation + rest.Position
end

function Carry.BeginAltarToss(item: Types.Item, fromTable: boolean, now: number, restoreTool: boolean?): ()
	local from = Carry.LogicalPivot(item)
	Carry.Detach(item, restoreTool)
	FreezePose(item, false)
	local flightStarts = now + (if fromTable then Altar.LiftSeconds else 0)
	local landSeconds = if fromTable then Altar.TableLandingSeconds else Altar.LandSeconds
	local mouth = Scene.AltarMouth.WorldCFrame
	local yaw = if item.paintFlipped then math.pi else 0
	local rest = mouth * CFrame.new(0, -Altar.IntakeDepth, 0) * CFrame.Angles(GameConfig.Paint.Camera.LiePitch, 0, 0)
		* CFrame.Angles(0, yaw, 0)
	if fromTable then rest = MatchPaintedHeading(item.model, from, rest) end
	item.altarToss = {
		from = from,
		mouth = mouth,
		rest = rest,
		started = now,
		flightStarts = flightStarts,
		landEnds = flightStarts + Altar.FlightSeconds + landSeconds,
	}
	item.motionState = "AltarToss"
	item.model:SetAttribute("MotionState", "AltarToss")
end
function Carry.AdvanceAltarToss(item: Types.Item, now: number): boolean
	local toss = item.altarToss
	if not toss then return false end
	local landEnds = toss.landEnds or (toss.flightStarts + Altar.FlightSeconds + (Altar.LandSeconds or 0.32))
	if now < landEnds then
		return false
	end
	local model = item.model
	model:PivotTo(toss.rest)
	local pivot = model:GetPivot()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CFrame = toss.rest * AltarRestOffset(part, model, pivot)
		end
	end
	AnchorAltarBody(item)
	return true
end
function Carry.RecoverPool(item: Types.Item): ()
	item.poolToss = nil
	NPC.StopMotion(item)
	local target = Scene.PoolDropTarget(random)
	item.model:PivotTo(target)
	Ragdoll.SetMode(item.model, "Loose")
	ReleasePool(item)
end
function Carry.Drop(item: Types.Item, position: Vector3, restoreTool: boolean?): ()
	local owner=item.holder
	local character=owner and owner.Character
	local primary=item.model.PrimaryPart
	local movingPart = item.carrySupport or primary
	local velocity=if movingPart then movingPart.AssemblyLinearVelocity else Vector3.zero
	local pose=Carry.LogicalPivot(item)
	Carry.Detach(item, restoreTool)
	local ignored: {Instance}={item.model}
	if character then table.insert(ignored,character) end
	local fallback=if item.kind=="Body" then Scene.PoolPickup.Position else Scene.Shelf.Position
	local safePose=Scene.SafePose(position,fallback,ignored)
	if item.kind=="Body" then
		local params=OverlapParams.new()
		params.FilterType,params.FilterDescendantsInstances=Enum.RaycastFilterType.Exclude,ignored
		params.RespectCanCollide=true
		local frame,size=item.model:GetBoundingBox()
		local blocked=#workspace:GetPartBoundsInBox(frame,size*0.85,params)>0
		if not owner or blocked or pose.Position.Y < -35 then
			item.model:PivotTo(pose + (safePose.Position-pose.Position))
		end
		if Config.GroundRootEnabled then
			local forward=if character then character:GetPivot().LookVector else pose.LookVector
			Ground.Place(item,forward,velocity)
		else
			Ragdoll.SetMode(item.model,"Loose")
			if velocity.Magnitude>Config.DropMaximumSpeed then velocity=velocity.Unit*Config.DropMaximumSpeed end
			for _,part in item.model:GetDescendants() do
				if part:IsA("BasePart") then part.AssemblyLinearVelocity=velocity end
			end
			if character then ReleaseContacts(item,character) end
		end
	else
		item.model:PivotTo(safePose)
		for _,part in item.model:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored,part.CanCollide,part.CanTouch,part.Massless=false,true,true,false
				part.AssemblyLinearVelocity,part.AssemblyAngularVelocity=Vector3.zero,Vector3.zero
			end
		end
	end
	item.location,item.motionState="Ground","Down"
	item.model:SetAttribute("MotionState","Down")
	item.version+=1
end
function Carry.Update(item: Types.Item, now: number): boolean
	if item.releaseUntil and now>=item.releaseUntil then
		local character=item.releaseCharacter
		local overlapping=false
		if character and character.Parent then
			local params=OverlapParams.new()
			params.FilterType,params.FilterDescendantsInstances=Enum.RaycastFilterType.Include,{character}
			for _,part in item.model:GetChildren() do
				if part:IsA("BasePart") and part.CanCollide and #workspace:GetPartsInPart(part,params)>0 then overlapping=true;break end
			end
		end
		if overlapping then item.releaseUntil=now+.15 else ClearRelease(item) end
	end
	if item.carrySlot then
		local holder = item.holder
		if holder then
			local character = holder.Character
			local support = item.carrySupport
			if not character or not support or not support:IsDescendantOf(character) then
				local replacement, scale, level = nil, Vector3.one, 1
				if character then replacement, scale, level = ResolveCarrySupport(character, item.carryLevel or 1) end
				if replacement then
					return Carry.SetSlot(item, replacement, scale, level, item.carryLayer or 0, now, nil)
				end
				Carry.Drop(item, Carry.LogicalTorso(item).Position)
				return true
			end
		end
		return false
	end
	local target=item.carryTarget
	local torso=item.model:FindFirstChild("UpperTorso")
	if item.holder and target and torso and torso:IsA("BasePart") then
		local character = item.holder.Character
		if not character or not target:IsDescendantOf(character) then Carry.Drop(item,torso.Position);return true end
		local support=target.Parent
		if support and support:IsA("BasePart") then
			UpdateCarriedSupportPose(item, support, target, torso, now, support.AssemblyLinearVelocity)
		end
	end
	return false
end
return Carry
