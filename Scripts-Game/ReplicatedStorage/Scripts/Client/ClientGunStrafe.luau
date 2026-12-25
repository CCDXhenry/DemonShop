-- 客户端持枪扫射表现：程序化旋转 R15 下半身并反向补偿腰部，后退时倒放本地走跑动画
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local PersonalRules = require(Shared:WaitForChild("PersonalUpgradeRules"))
local GunStrafeRules = require(Shared:WaitForChild("GunStrafeRules"))

local ClientGunStrafe = {}
ClientGunStrafe.__index = ClientGunStrafe

local localPlayer = Players.LocalPlayer
local YawApplyEpsilon = 0.0001

type Joint = Motor6D | AnimationConstraint

type PlayerStrafeState = {
	character: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	rootJoint: Joint?,
	waistJoint: Joint?,
	currentYaw: number,
	isReversing: boolean,
	appliedRootOffset: CFrame?,
	appliedWaistOffset: CFrame?,
	locomotionAnimIds: { [string]: boolean },
	locomotionScanned: boolean,
	reversedTracks: { [AnimationTrack]: boolean },
}

export type Controller = typeof(setmetatable({} :: {
	states: { [Player]: PlayerStrafeState },
	destroyed: boolean,
}, ClientGunStrafe))

local function IsGrounded(humanoid: Humanoid): boolean
	if humanoid.FloorMaterial == Enum.Material.Air then
		return false
	end
	local state = humanoid:GetState()
	return state == Enum.HumanoidStateType.Running
		or state == Enum.HumanoidStateType.RunningNoPhysics
		or state == Enum.HumanoidStateType.Landed
end

local function FindJoint(character: Model, partName: string, jointName: string): Joint?
	local part = character:FindFirstChild(partName)
	if not part then
		return nil
	end
	local joint = part:FindFirstChild(jointName)
	if joint then
		if joint:IsA("Motor6D") then
			return joint
		elseif joint:IsA("AnimationConstraint") then
			return joint
		end
	end
	return nil
end

local function IsJointKinematic(joint: Joint): boolean
	return joint.Enabled and (not joint:IsA("AnimationConstraint") or joint.IsKinematic)
end

local function GetJointC0(joint: Joint): CFrame
	if joint:IsA("Motor6D") then
		return joint.C0
	end
	local att0 = joint.Attachment0
	return if att0 then att0.CFrame else CFrame.identity
end

local function GetTransform(joint: Joint): CFrame
	if joint:IsA("Motor6D") then
		return joint.Transform
	end
	return joint.Transform
end

local function SetTransform(joint: Joint, value: CFrame): ()
	if joint:IsA("Motor6D") then
		joint.Transform = value
	else
		joint.Transform = value
	end
end

local function ScanLocomotionAnimIds(character: Model): ({ [string]: boolean }, boolean)
	local animate = character:FindFirstChild("Animate")
	if not animate then
		return {}, false
	end
	local ids: { [string]: boolean } = {}
	for _, folderName in { "walk", "run" } do
		local container = animate:FindFirstChild(folderName)
		if container then
			for _, desc in container:GetDescendants() do
				if desc:IsA("Animation") and desc.AnimationId ~= "" then
					ids[desc.AnimationId] = true
				end
			end
		end
	end
	return ids, true
end

local function RestoreJointOffset(joint: Joint?, offset: CFrame?): ()
	if joint and offset and joint.Parent then
		SetTransform(joint, offset:Inverse() * GetTransform(joint))
	end
end

local function RestoreReversedTracks(state: PlayerStrafeState): ()
	for track in state.reversedTracks do
		if track.Speed < 0 then
			track:AdjustSpeed(math.abs(track.Speed))
		end
	end
	table.clear(state.reversedTracks)
end

local function RestoreState(state: PlayerStrafeState): ()
	RestoreJointOffset(state.rootJoint, state.appliedRootOffset)
	state.appliedRootOffset = nil
	RestoreJointOffset(state.waistJoint, state.appliedWaistOffset)
	state.appliedWaistOffset = nil
end

local function IsRemoteGunActive(targetPlayer: Player, character: Model, humanoid: Humanoid): boolean
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 or humanoid.Health <= 0 then
		return false
	end
	if targetPlayer:GetAttribute("Painting") == true then
		return false
	end
	local tool = PersonalRules.FindWeapon(character)
	if not tool then
		return false
	end
	local level = PersonalRules.ResolveWeaponLevel(tool, character)
	if not level or PersonalRules.IsMeleeWeapon(level) then
		return false
	end
	return true
end

local function IsLocomotionTrack(track: AnimationTrack, animIds: { [string]: boolean }): boolean
	if track.Priority ~= Enum.AnimationPriority.Core or not track.Looped then
		return false
	end
	local anim: Animation? = track.Animation
	if next(animIds) ~= nil then
		if anim then
			return animIds[anim.AnimationId] == true
		end
		return false
	end
	return track.Name == "WalkAnim" or track.Name == "RunAnim"
end

local function SyncLocalReverseTracks(state: PlayerStrafeState): ()
	if not state.isReversing then
		if next(state.reversedTracks) ~= nil then
			RestoreReversedTracks(state)
		end
		return
	end
	local animator = state.humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	if not state.locomotionScanned then
		local ids, scanned = ScanLocomotionAnimIds(state.character)
		state.locomotionAnimIds = ids
		state.locomotionScanned = scanned
	end
	for _, track in animator:GetPlayingAnimationTracks() do
		if IsLocomotionTrack(track, state.locomotionAnimIds) then
			if track.Speed > 0 then
				track:AdjustSpeed(-track.Speed)
			end
			state.reversedTracks[track] = true
		end
	end
end

local function CreatePlayerState(targetPlayer: Player, character: Model): PlayerStrafeState?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or not rootPart:IsA("BasePart") then
		return nil
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return nil
	end
	local rootJoint = FindJoint(character, "LowerTorso", "Root")
	local waistJoint = FindJoint(character, "UpperTorso", "Waist")
	if not rootJoint or not waistJoint then
		return nil
	end
	local ids: { [string]: boolean } = {}
	local scanned = false
	if targetPlayer == localPlayer then
		ids, scanned = ScanLocomotionAnimIds(character)
	end
	return {
		character = character,
		humanoid = humanoid,
		rootPart = rootPart,
		rootJoint = rootJoint,
		waistJoint = waistJoint,
		currentYaw = 0,
		isReversing = false,
		appliedRootOffset = nil,
		appliedWaistOffset = nil,
		locomotionAnimIds = ids,
		locomotionScanned = scanned,
		reversedTracks = {},
	}
end

function ClientGunStrafe.new(): Controller
	return setmetatable({
		states = {},
		destroyed = false,
	}, ClientGunStrafe)
end

function ClientGunStrafe.Restore(self: Controller): ()
	if self.destroyed then
		return
	end
	for _, state in self.states do
		RestoreState(state)
	end
end

function ClientGunStrafe.Apply(self: Controller, dt: number, localAimActive: boolean): ()
	if self.destroyed then
		return
	end

	for p, state in self.states do
		if not p.Parent or p.Character ~= state.character then
			RestoreState(state)
			RestoreReversedTracks(state)
			self.states[p] = nil
		end
	end

	local cfg = Config.Combat.Strafe
	for _, p in Players:GetPlayers() do
		local character = p.Character
		if not character then
			continue
		end
		local state = self.states[p]
		if not state then
			local created = CreatePlayerState(p, character)
			if not created then
				continue
			end
			state = created
			self.states[p] = created
		elseif not state.rootJoint or not state.rootJoint.Parent or not state.waistJoint or not state.waistJoint.Parent then
			state.rootJoint = FindJoint(character, "LowerTorso", "Root")
			state.waistJoint = FindJoint(character, "UpperTorso", "Waist")
		end

		local humanoid = state.humanoid
		local rootPart = state.rootPart
		if not state.rootJoint or not state.waistJoint then
			continue
		end

		local isLocal = p == localPlayer
		local gunActive = if isLocal
			then (localAimActive and humanoid.RigType == Enum.HumanoidRigType.R15 and humanoid.Health > 0)
			else IsRemoteGunActive(p, character, humanoid)

		local grounded = IsGrounded(humanoid)
		local moving = false
		local moveDir = Vector3.zero
		if gunActive then
			if isLocal then
				local rawMove = humanoid.MoveDirection
				local flatMove = Vector3.new(rawMove.X, 0, rawMove.Z)
				if flatMove.Magnitude >= cfg.localMoveThreshold then
					moving = true
					moveDir = flatMove
				end
			else
				local vel = rootPart.AssemblyLinearVelocity
				local flatVel = Vector3.new(vel.X, 0, vel.Z)
				if flatVel.Magnitude >= cfg.remoteSpeedThreshold then
					moving = true
					moveDir = flatVel
				end
			end
		end

		local targetYaw = 0
		local isReversing = false
		if gunActive then
			local computed = GunStrafeRules.ComputeTarget(
				rootPart.CFrame.LookVector,
				moveDir,
				state.isReversing,
				grounded,
				moving,
				cfg
			)
			targetYaw = computed.targetYaw
			isReversing = computed.isReversing
		end

		local rate = if gunActive and moving and grounded then cfg.turnRate else cfg.returnRate
		state.currentYaw = GunStrafeRules.StepYaw(state.currentYaw, targetYaw, dt, rate)
		state.isReversing = isReversing

		if isLocal then
			SyncLocalReverseTracks(state)
		end

		if math.abs(state.currentYaw) > YawApplyEpsilon then
			local rootJoint = state.rootJoint
			local waistJoint = state.waistJoint
			if rootJoint and waistJoint and IsJointKinematic(rootJoint) and IsJointKinematic(waistJoint) then
				local rootAxis = GetJointC0(rootJoint):VectorToObjectSpace(Vector3.yAxis)
				local rootOffset = CFrame.fromAxisAngle(rootAxis, state.currentYaw)
				SetTransform(rootJoint, rootOffset * GetTransform(rootJoint))
				state.appliedRootOffset = rootOffset

				local waistAxis = GetJointC0(waistJoint):VectorToObjectSpace(Vector3.yAxis)
				local waistOffset = CFrame.fromAxisAngle(waistAxis, -state.currentYaw)
				SetTransform(waistJoint, waistOffset * GetTransform(waistJoint))
				state.appliedWaistOffset = waistOffset
			end
		end
	end
end

function ClientGunStrafe.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, state in self.states do
		RestoreState(state)
		RestoreReversedTracks(state)
	end
	table.clear(self.states)
end

return ClientGunStrafe
