-- 工作台展示：双轴白膜零重力甩动物理、停转回正与旁观者插值。
--!strict
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local GameConfig=require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Pose=require(ReplicatedStorage.Scripts.Shared.PaintBodyPose)
local Config=require(ReplicatedStorage.Scripts.Shared.PhysicsConfig)
local Types=require(ReplicatedStorage.Scripts.Shared.GameTypes)
local Rotation=require(ReplicatedStorage.Scripts.Shared.PaintRotation)
local Presentation={}
Presentation.__index=Presentation
export type Presentation=typeof(setmetatable({} :: {
	model: Model?,parts: {[string]: BasePart},
	sockets: {BallSocketConstraint},baseFriction: {[BallSocketConstraint]: number},
	antiGravity: {[BasePart]: VectorForce},aligners: {[BasePart]: AlignOrientation},
	orientation: CFrame,targetOrientation: CFrame,
	dynamic: boolean,spinning: boolean,
	flipped: boolean,flipAnim: { started: number, duration: number }?,flipLift: number,
	tremor: { started: number, duration: number, amplitude: number }?,
	targetBodyPose: Types.BodyPose?,restBodyPose: Types.BodyPose?,
	geometry: Rotation.Geometry?, center: Vector3?,
	faceShellOffset: CFrame?,
	faceShellTremorOffset: CFrame,
},Presentation))
function Presentation.new(): Presentation
	return setmetatable({
		model=nil,parts={},sockets={},baseFriction={},antiGravity={},aligners={},
		orientation=CFrame.identity,targetOrientation=CFrame.identity,
		dynamic=false,spinning=false,flipped=false,flipAnim=nil,flipLift=0,targetBodyPose=nil,restBodyPose=nil,
		faceShellOffset=nil,
		faceShellTremorOffset=CFrame.identity,
	},Presentation)
end
function Presentation.Clear(self: Presentation): ()
	for _,socket in self.sockets do
		if socket.Parent then socket.Enabled=false end
	end
	for _,align in self.aligners do
		if align.Parent then align.Enabled=false; align:Destroy() end
	end
	for _,force in self.antiGravity do
		if force.Parent then force.Enabled=false end
		local attachment=force.Attachment0
		if attachment and attachment.Parent then attachment:Destroy() end
		if force.Parent then force:Destroy() end
	end
	table.clear(self.sockets)
	table.clear(self.baseFriction)
	table.clear(self.aligners)
	table.clear(self.antiGravity)
	table.clear(self.parts)
	self.model,self.targetBodyPose,self.restBodyPose=nil,nil,nil
	self.geometry,self.center,self.faceShellOffset=nil,nil,nil
	self.faceShellTremorOffset=CFrame.identity
	self.dynamic,self.spinning=false,false
	self.flipped,self.flipAnim,self.flipLift=false,nil,0
end
local function ApplySocketFriction(self: Presentation,scale: number): ()
	for _,socket in self.sockets do
		local base=self.baseFriction[socket]
		if base then socket.MaxFrictionTorque=base*scale end
	end
end
-- 副本及可见性交接由白膜管理器独占；此控制器只持有当前工位姿态。
function Presentation.Attach(self: Presentation,source: Model,model: Model,rootDrive: Instance,receivedPose: Types.BodyPose?)
	self:Clear()
	self.model=model
	local head=model:FindFirstChild("Head")
	local shell=model:FindFirstChild("FaceShell")
	if head and head:IsA("BasePart") and shell and shell:IsA("BasePart") then
		local headRest,shellRest=head:GetAttribute("RestPose"),shell:GetAttribute("RestPose")
		self.faceShellOffset=if typeof(headRest)=="CFrame" and typeof(shellRest)=="CFrame"
			then headRest:ToObjectSpace(shellRest)
			else head.CFrame:ToObjectSpace(shell.CFrame)
	end
	local torso=model:FindFirstChild("UpperTorso")
	assert(torso and torso:IsA("BasePart"),"Painting body requires UpperTorso")
	for _,instance in model:GetDescendants() do
		if instance:IsA("LuaSourceContainer") or instance:IsA("Humanoid") then instance:Destroy()
		elseif instance:IsA("Motor6D") then
			instance.Enabled=instance==rootDrive
			instance.Transform=CFrame.identity
		elseif instance:IsA("AnimationConstraint") then
			instance.Enabled=instance==rootDrive
			instance.IsKinematic=true
			instance.Transform=CFrame.identity
		elseif instance:IsA("BallSocketConstraint") then
			instance.Enabled=false
			self.baseFriction[instance]=instance.MaxFrictionTorque
			instance.MaxFrictionTorque*=Config.TableRecoverFrictionScale
			if string.find(instance.Name,"Neck") then instance.UpperAngle=Config.TableNeckAngle end
			table.insert(self.sockets,instance)
		elseif instance:IsA("Constraint") then
			if not instance:IsA("NoCollisionConstraint") and instance.Name ~= "FaceShellWeld" and instance.Name ~= "PrototypeMeshWeld" then instance:Destroy() end
		elseif instance:IsA("Attachment") and instance.Name=="TableZeroGravityAttachment" then
			instance:Destroy()
		elseif instance:IsA("BasePart") then
			local isFaceShell = instance.Name == "FaceShell"
			local isPrototype = instance:GetAttribute("PrototypeMesh") == true
			instance.Anchored = not isPrototype
			instance.CanCollide,instance.CanTouch=false,false
			instance.CanQuery=not isFaceShell and not isPrototype and instance.Name~="HumanoidRootPart" and instance:GetAttribute("Paintable")==true
			instance.Massless=isFaceShell or isPrototype or instance.Name=="HumanoidRootPart"
			instance.LocalTransparencyModifier=0
			if isFaceShell then
				for _, decalName in { "FaceDecal", "FaceDecalOverlay" } do
					local decal=instance:FindFirstChild(decalName)
					if decal and decal:IsA("Decal") then
						(decal :: any).LocalTransparencyModifier=0
					end
				end
			end
			instance.AssemblyLinearVelocity,instance.AssemblyAngularVelocity=Vector3.zero,Vector3.zero
			if not isPrototype then
				self.parts[instance.Name]=instance
			end
			if not isFaceShell and not isPrototype and instance.Name~="UpperTorso" and instance.Name~="HumanoidRootPart" then
				local attachment=Instance.new("Attachment")
				attachment.Name="TableZeroGravityAttachment"
				attachment.Parent=instance
				local force=Instance.new("VectorForce")
				force.Name="TableZeroGravityForce"
				force.Attachment0=attachment
				force.RelativeTo=Enum.ActuatorRelativeTo.World
				force.ApplyAtCenterOfMass=true
				force.Force=Vector3.zero
				force.Enabled=false
				force.Parent=instance
				self.antiGravity[instance]=force
				local align=Instance.new("AlignOrientation")
				align.Name="TablePoseAlign"
				align.Mode=Enum.OrientationAlignmentMode.OneAttachment
				align.Attachment0=attachment
				align.RigidityEnabled=false
				align.MaxAngularVelocity=Config.TableRecoverMaxAngularVelocity
				align.Responsiveness=Config.TableRecoverResponsiveness
				align.MaxTorque=0
				align.CFrame=CFrame.identity
				align.Enabled=false
				align.Parent=instance
				self.aligners[instance]=align
			end
		end
	end
	local initialPose=receivedPose or Pose.Capture(source)
	self.targetBodyPose=initialPose
	self.restBodyPose=table.clone(initialPose)
	self.orientation=CFrame.identity
	self.flipped=false
	self.flipAnim=nil
end
function Presentation.IsFlipping(self: Presentation): boolean
	return self.flipAnim~=nil
end
function Presentation.SetFlipped(self: Presentation,flipped: boolean,animate: boolean): ()
	if self.flipped==flipped and (not animate or not flipped) then
		if not self.flipAnim then
			local flat=Rotation.FlatOrientation(flipped)
			self.orientation=flat
			self.targetOrientation=flat
		end
		return
	end
	local wasFlipped=self.flipped
	self.flipped=flipped
	if flipped and animate and not wasFlipped then
		self.flipAnim={started=os.clock(),duration=GameConfig.Paint.Flip.Seconds}
	else
		self.flipAnim=nil
		local flat=Rotation.FlatOrientation(flipped)
		self.orientation=flat
		self.targetOrientation=flat
	end
end
function Presentation.CapturePose(self: Presentation): Types.BodyPose?
	if not self.dynamic or not self.model then return nil end
	return Pose.Capture(self.model)
end
function Presentation.SetFaceShellOffset(self: Presentation, offset: CFrame): ()
	self.faceShellTremorOffset = offset
end

function Presentation.StartTremor(self: Presentation, duration: number?, amplitude: number?): ()
	self.tremor = {
		started = os.clock(),
		duration = math.max(0.05, duration or 0.30),
		amplitude = math.max(0, amplitude or 0.045),
	}
end

function Presentation.Update(self: Presentation,pose: CFrame,dt: number,immediate: boolean): ()
	local tremor = self.tremor
	if tremor then
		local elapsed = os.clock() - tremor.started
		if elapsed >= tremor.duration or immediate then
			self.tremor = nil
		else
			local decay = 1 - elapsed / tremor.duration
			local phase = elapsed * 55 * math.pi * 2
			local amp = tremor.amplitude * decay * decay
			local ox = math.sin(phase) * amp
			local oz = math.cos(phase * 1.17) * amp * 0.65
			local roll = math.sin(phase * 0.83) * amp * 0.45
			pose = CFrame.new(ox, math.abs(oz) * 0.35, oz) * pose * CFrame.Angles(0, 0, roll)
		end
	end
	local effectivePose=pose
	local animatingFlip=false
	local currentFlipLift=0
	if not GameConfig.Paint.Flip.RotationEnabled then
		local anim=self.flipAnim
		if anim then
			local alpha=math.clamp((os.clock()-anim.started)/math.max(anim.duration,0.01),0,1)
			local flipRot,lift=Rotation.FlipFrame(alpha)
			self.orientation=flipRot
			self.targetOrientation=flipRot
			effectivePose=pose+Vector3.yAxis*lift
			currentFlipLift=lift
			animatingFlip=true
			if alpha>=1 then
				self.flipAnim=nil
			end
		else
			local flat=Rotation.FlatOrientation(self.flipped)
			self.orientation=flat
			self.targetOrientation=flat
		end
	end
	self.flipLift=currentFlipLift
	local prevOrientation=self.orientation
	local alpha=if immediate or animatingFlip then 1 else 1-math.exp(-Config.TableObserverResponse*dt)
	self.orientation=if immediate or animatingFlip then self.targetOrientation else self.orientation:Lerp(self.targetOrientation,alpha)
	local model,frames=self.model,self.targetBodyPose
	if not model or not frames then return end
	local hadGeometry=self.geometry~=nil
	local geometry=self.geometry
	if not geometry then
		local created=Rotation.Create(model,frames)
		self.geometry=created
		geometry=created
	end
	if not geometry then return end
	local rotated=Rotation.Pose(effectivePose,geometry,self.orientation)
	local pivotWorld=rotated:PointToWorldSpace(geometry.center)
	self.center=pivotWorld
	local support=rotated*geometry.rest

	local wantDynamic=immediate and GameConfig.Paint.Flip.PhysicsEnabled==true
	local delta=self.orientation*prevOrientation:Inverse()
	local localAxis,deltaAngle=delta:ToAxisAngle()
	local absAngle=math.abs(deltaAngle)
	local isJump=absAngle>Config.TableSpinResetAngle
	local angularSpeed=if dt>1e-4 and not isJump then math.min(absAngle/dt,Config.MaximumAngularSpeed*2) else 0
	local isSpinning=wantDynamic and GameConfig.Paint.Flip.RotationEnabled==true and angularSpeed>Config.TableSpinThreshold and localAxis.Magnitude>1e-4

	if self.dynamic~=wantDynamic then
		if wantDynamic then
			for name,frame in frames do
				local part=self.parts[name]
				if part then
					part.CFrame=support*frame
					part.AssemblyLinearVelocity,part.AssemblyAngularVelocity=Vector3.zero,Vector3.zero
				end
			end
			local rootPart=self.parts.HumanoidRootPart
			if rootPart then rootPart.AssemblyLinearVelocity,rootPart.AssemblyAngularVelocity=Vector3.zero,Vector3.zero end
			self.dynamic=true
			self.spinning=isSpinning
			ApplySocketFriction(self,if isSpinning then Config.TableSpinFrictionScale else Config.TableRecoverFrictionScale)
			for _,socket in self.sockets do socket.Enabled=true end
			for name,part in self.parts do part.Anchored=name=="UpperTorso" end
			local gravity=workspace.Gravity
			for part,force in self.antiGravity do
				force.Force=Vector3.new(0,part.AssemblyMass*gravity,0)
				force.Enabled=true
			end
		else
			local captured=Pose.Capture(model)
			if next(captured)~=nil then
				self.targetBodyPose=captured
				frames=captured
			end
			self.dynamic=false
			self.spinning=false
			for _,align in self.aligners do
				align.Enabled=false
				align.MaxTorque=0
			end
			for _,force in self.antiGravity do
				force.Enabled=false
				force.Force=Vector3.zero
			end
			for _,socket in self.sockets do socket.Enabled=false end
			for _,part in self.parts do
				part.Anchored=true
				part.AssemblyLinearVelocity,part.AssemblyAngularVelocity=Vector3.zero,Vector3.zero
			end
		end
	end
	local torso=self.parts.UpperTorso
	if torso then torso.CFrame=support end
	if wantDynamic then
		if self.spinning~=isSpinning then
			self.spinning=isSpinning
			ApplySocketFriction(self,if isSpinning then Config.TableSpinFrictionScale else Config.TableRecoverFrictionScale)
		end
		local worldAxis: Vector3?=nil
		if isSpinning then
			local axis=pose:VectorToWorldSpace(localAxis)
			if axis.Magnitude>1e-4 then worldAxis=axis.Unit end
		end
		local gravity=workspace.Gravity
		for part,force in self.antiGravity do
			local mass=part.AssemblyMass
			local totalForce=Vector3.new(0,mass*gravity,0)
			if isSpinning and worldAxis then
				local rel=part.CFrame.Position-pivotWorld
				local radial=rel-worldAxis*rel:Dot(worldAxis)
				local radialMag=radial.Magnitude
				if radialMag>1e-4 then
					local accel=math.min(angularSpeed*angularSpeed*radialMag*Config.TableCentrifugalBoost,Config.TableMaxCentrifugalAccel)
					totalForce+=radial/radialMag*(mass*accel)
				end
			end
			force.Force=totalForce
		end
		local restFrames=self.restBodyPose or frames
		local torquePerMass=if isSpinning then Config.TableSpinAlignTorquePerMass else Config.TableRecoverTorquePerMass
		local responsiveness=if isSpinning then Config.TableSpinAlignResponsiveness else Config.TableRecoverResponsiveness
		for part,align in self.aligners do
			local restFrame=restFrames[part.Name]
			if restFrame then
				align.CFrame=(support*restFrame).Rotation
				align.MaxTorque=math.max(part.AssemblyMass,0.05)*torquePerMass
				align.Responsiveness=responsiveness
				align.Enabled=true
			end
		end
		for _,part in self.parts do
			if part.Anchored then continue end
			local velocity,angular=part.AssemblyLinearVelocity,part.AssemblyAngularVelocity
			if velocity.Magnitude>Config.MaximumLinearSpeed then part.AssemblyLinearVelocity=velocity.Unit*Config.MaximumLinearSpeed end
			if angular.Magnitude>Config.MaximumAngularSpeed then part.AssemblyAngularVelocity=angular.Unit*Config.MaximumAngularSpeed end
		end
	else
		for name,frame in frames do
			local part=self.parts[name]
			if part and name~="UpperTorso" then
				local target=support*frame
				part.CFrame=if not hadGeometry or immediate or animatingFlip then target else part.CFrame:Lerp(target,alpha)
			end
		end
		local head,shell,offset=self.parts.Head,self.parts.FaceShell,self.faceShellOffset
		if head and shell and offset then
			shell.CFrame=head.CFrame*offset*self.faceShellTremorOffset
		end
	end
end
return Presentation
