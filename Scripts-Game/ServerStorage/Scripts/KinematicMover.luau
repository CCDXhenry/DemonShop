-- 无碰撞非锚定运动学物理驱动器：通过服务端单附件 AlignPosition/AlignOrientation 走引擎原生插值通道
--!strict

local KinematicMover = {}
KinematicMover.__index = KinematicMover

export type Options = {
	positionResponsiveness: number?,
	orientationResponsiveness: number?,
	maxVelocity: number?,
	maxAngularVelocity: number?,
	snapDistance: number?,
}

export type Mover = typeof(setmetatable({} :: {
	model: Model,
	root: BasePart,
	attachment: Attachment,
	alignPos: AlignPosition,
	alignOri: AlignOrientation,
	antiGravity: VectorForce,
	targetPose: CFrame,
	snapDistance: number,
	ownerLocked: boolean,
	destroyed: boolean,
}, KinematicMover))

local DEFAULT_POSITION_RESPONSIVENESS = 70
local DEFAULT_ORIENTATION_RESPONSIVENESS = 55
local DEFAULT_MAX_VELOCITY = 120
local DEFAULT_MAX_ANGULAR_VELOCITY = 40
local DEFAULT_SNAP_DISTANCE = 12

local ATTACHMENT_NAME = "KinematicMoverAttachment"
local ALIGN_POS_NAME = "KinematicMoverPosition"
local ALIGN_ORI_NAME = "KinematicMoverOrientation"
local ANTI_GRAVITY_NAME = "KinematicMoverAntiGravity"

local function ClearExistingConstraints(root: BasePart): ()
	for _, name in { ALIGN_POS_NAME, ALIGN_ORI_NAME, ANTI_GRAVITY_NAME, ATTACHMENT_NAME } do
		local existing = root:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end
end

local function ZeroVelocity(root: BasePart): ()
	pcall(function(): ()
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end)
end

function KinematicMover.Attach(model: Model, root: BasePart, initialPose: CFrame, options: Options?): Mover
	ClearExistingConstraints(root)

	root.Anchored = false
	root.Massless = false

	local attachment = Instance.new("Attachment")
	attachment.Name = ATTACHMENT_NAME
	attachment.Parent = root

	local posResp = if options and options.positionResponsiveness then options.positionResponsiveness else DEFAULT_POSITION_RESPONSIVENESS
	local oriResp = if options and options.orientationResponsiveness then options.orientationResponsiveness else DEFAULT_ORIENTATION_RESPONSIVENESS
	local maxVel = if options and options.maxVelocity then options.maxVelocity else DEFAULT_MAX_VELOCITY
	local maxAngVel = if options and options.maxAngularVelocity then options.maxAngularVelocity else DEFAULT_MAX_ANGULAR_VELOCITY
	local snapDist = if options and options.snapDistance then options.snapDistance else DEFAULT_SNAP_DISTANCE

	local alignPos = Instance.new("AlignPosition")
	alignPos.Name = ALIGN_POS_NAME
	alignPos.Mode = Enum.PositionAlignmentMode.OneAttachment
	alignPos.Attachment0 = attachment
	alignPos.ApplyAtCenterOfMass = true
	alignPos.ReactionForceEnabled = false
	alignPos.RigidityEnabled = false
	alignPos.MaxForce = math.huge
	alignPos.MaxVelocity = maxVel
	alignPos.Responsiveness = posResp
	alignPos.Position = initialPose.Position
	alignPos.Parent = root

	local alignOri = Instance.new("AlignOrientation")
	alignOri.Name = ALIGN_ORI_NAME
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = attachment
	alignOri.ReactionTorqueEnabled = false
	alignOri.RigidityEnabled = false
	alignOri.MaxTorque = math.huge
	alignOri.MaxAngularVelocity = maxAngVel
	alignOri.Responsiveness = oriResp
	alignOri.CFrame = initialPose.Rotation
	alignOri.Parent = root

	local antiGravity = Instance.new("VectorForce")
	antiGravity.Name = ANTI_GRAVITY_NAME
	antiGravity.Attachment0 = attachment
	antiGravity.RelativeTo = Enum.ActuatorRelativeTo.World
	antiGravity.ApplyAtCenterOfMass = true
	antiGravity.Force = Vector3.zero
	antiGravity.Parent = root

	local self: Mover = setmetatable({
		model = model,
		root = root,
		attachment = attachment,
		alignPos = alignPos,
		alignOri = alignOri,
		antiGravity = antiGravity,
		targetPose = initialPose,
		snapDistance = snapDist,
		ownerLocked = false,
		destroyed = false,
	}, KinematicMover)

	self:Snap(initialPose)
	return self
end

function KinematicMover.RefreshGravity(self: Mover): ()
	if self.destroyed or not self.antiGravity.Parent or not self.root.Parent then
		return
	end
	local ok, force = pcall(function(): Vector3
		local mass = self.root.AssemblyMass
		local gravity = workspace.Gravity
		if typeof(mass) == "number" and typeof(gravity) == "number" and mass > 0 and gravity > 0 then
			return Vector3.new(0, mass * gravity, 0)
		end
		return Vector3.zero
	end)
	self.antiGravity.Force = if ok and typeof(force) == "Vector3" then force else Vector3.zero
end

function KinematicMover.TryLockNetworkOwner(self: Mover): ()
	if self.destroyed or self.ownerLocked or not self.root:IsDescendantOf(workspace) then
		return
	end
	local ok, canSet = pcall(function(): boolean
		local allowed = self.root:CanSetNetworkOwnership()
		if allowed then
			self.root:SetNetworkOwner(nil)
		end
		return allowed
	end)
	if ok and canSet then
		self.ownerLocked = true
	end
end

function KinematicMover.Snap(self: Mover, targetPose: CFrame): ()
	if self.destroyed then
		return
	end
	self.targetPose = targetPose
	if self.alignPos.Parent then
		self.alignPos.Position = targetPose.Position
	end
	if self.alignOri.Parent then
		self.alignOri.CFrame = targetPose.Rotation
	end
	if self.model.Parent then
		self.model:PivotTo(targetPose)
	end
	ZeroVelocity(self.root)
	self:TryLockNetworkOwner()
	self:RefreshGravity()
end

function KinematicMover.SetTarget(self: Mover, targetPose: CFrame, forceSnap: boolean?): ()
	if self.destroyed or not self.root.Parent or not self.model.Parent then
		return
	end
	self:TryLockNetworkOwner()
	self:RefreshGravity()
	local dist = (self.root.Position - targetPose.Position).Magnitude
	if forceSnap == true or dist > self.snapDistance then
		self:Snap(targetPose)
		return
	end
	self.targetPose = targetPose
	self.alignPos.Position = targetPose.Position
	self.alignOri.CFrame = targetPose.Rotation
end

function KinematicMover.Destroy(self: Mover): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	if self.alignPos.Parent then
		self.alignPos:Destroy()
	end
	if self.alignOri.Parent then
		self.alignOri:Destroy()
	end
	if self.antiGravity.Parent then
		self.antiGravity:Destroy()
	end
	if self.attachment.Parent then
		self.attachment:Destroy()
	end
end

return KinematicMover
