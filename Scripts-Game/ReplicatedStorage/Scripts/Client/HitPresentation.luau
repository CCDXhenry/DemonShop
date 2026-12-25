-- 白膜受击表现：本地关节叠加、有限命中特效池及可撤销的相机冲击
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Rules = require(ReplicatedStorage.Scripts.Shared.HitFeedbackRules)
local ModelTemplates = require(ReplicatedStorage.Scripts.Shared.ModelTemplates)
local Presentation = {}
Presentation.__index = Presentation
type Pose = { model: Model, joints: {Motor6D}, started: number, direction: Vector3, hits: number }
type JointOffset = { base: CFrame, applied: CFrame, offset: CFrame }
type JointCache = {model: Model, joints: {Motor6D}}
type Effect = { id: string, host: BasePart, emitters: { ParticleEmitter }, started: number, final: boolean, active: boolean, maxLifetime: number }
export type Presentation = typeof(setmetatable({} :: {
	poses: {[string]: Pose}, cache: {[string]: JointCache}, offsets: {[Motor6D]: JointOffset}, pool: {Effect},
	managed: ((string, Model) -> boolean)?,
	camera: Camera?, cameraOffset: CFrame, cameraApplied: CFrame?, shakeStarted: number?, shakeFinal: boolean,
}, Presentation))
local function CreateParticleEffect(id: string, started: number, final: boolean): Effect?
	local template = ModelTemplates.FindEffectInstance("LivingOrganismImpact")
	if not template or not template:IsA("BasePart") then
		return nil
	end
	local host = template:Clone()
	host.Name = "LocalHitBurst"
	host.Anchored = true
	host.CanCollide = false
	host.CanTouch = false
	host.CanQuery = false
	host.CastShadow = false
	host.Transparency = 1
	local emitters: { ParticleEmitter } = {}
	local maxLifetime = 0.35
	for _, descendant in host:GetDescendants() do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = false
			table.insert(emitters, descendant)
			if descendant.Lifetime.Max > maxLifetime then
				maxLifetime = descendant.Lifetime.Max
			end
		end
	end
	host.Parent = workspace
	return {
		id = id,
		host = host,
		emitters = emitters,
		started = started,
		final = final,
		active = false,
		maxLifetime = maxLifetime,
	}
end
local function EmitEffect(effect: Effect, scale: number): ()
	for _, emitter in effect.emitters do
		if not emitter.Parent then continue end
		local rawCount = emitter:GetAttribute("EmitCount")
		local baseCount = if typeof(rawCount) == "number" then rawCount else 1
		emitter:Emit(math.max(1, math.round(baseCount * scale)))
	end
end
function Presentation.new(): Presentation
	return setmetatable({poses={},cache={},offsets={},pool={},camera=nil,cameraOffset=CFrame.identity,cameraApplied=nil,shakeStarted=nil,shakeFinal=false}, Presentation)
end
function Presentation.Restore(self: Presentation): ()
	for joint, offset in self.offsets do
		if joint.Parent then joint.Transform = if joint.Transform==offset.applied then offset.base else joint.Transform end
	end
	table.clear(self.offsets)
end
function Presentation.Remove(self: Presentation, id: string, retainCache: boolean?): ()
	local pose = self.poses[id]
	if pose then
		for _, joint in pose.joints do
			local offset = self.offsets[joint]
			if offset and joint.Parent then joint.Transform = if joint.Transform==offset.applied then offset.base else joint.Transform end
			self.offsets[joint] = nil
		end
	end
	self.poses[id] = nil
	if not retainCache then self.cache[id]=nil end
end
function Presentation.RejectPose(self: Presentation, id: string, started: number): ()
	local pose = self.poses[id]
	if pose and pose.started == started then self:Remove(id, true) end
end
function Presentation.Play(self: Presentation, id: string, model: Model, hits: number, direction: Vector3, started: number): ()
	local pose: Pose? = self.poses[id]
	if pose and pose.model ~= model then self:Remove(id); pose=nil end
	if not pose then
		local cached=self.cache[id]
		if not cached or cached.model~=model then
			local joints: {Motor6D} = {}
			for _, joint in model:GetDescendants() do
				if joint:IsA("Motor6D") and (joint.Name=="Waist" or joint.Name=="Neck" or string.find(joint.Name,"Shoulder")) then
					table.insert(joints,joint)
				end
			end
			local created: JointCache={model=model,joints=joints}
			self.cache[id]=created
			cached=created
		end
		if not cached then return end
		local joints=cached.joints
		pose={model=model,joints=joints,started=started,direction=direction,hits=hits}
		self.poses[id]=pose
	end
	if pose then pose.started,pose.direction,pose.hits=started,direction,hits end
end
-- 兼容包络只计算偏移；接管的展示关节由管理器一次提交。
function Presentation.Sample(self: Presentation, id: string, name: string, now: number): CFrame?
	local pose = self.poses[id]
	if not pose or (name ~= "Waist" and name ~= "Neck" and not string.find(name,"Shoulder")) then return nil end
	local root = pose.model.PrimaryPart
	if not root then return nil end
	local age = now-pose.started
	local duration = if pose.hits==1 then Config.Combat.HitFeedback.PoseSeconds else Config.Combat.HitFeedback.SecondPoseSeconds
	if age < 0 or age >= duration then return nil end
	local direction=root.CFrame:VectorToObjectSpace(pose.direction)
	local angle=if pose.hits==1 then Config.Combat.HitFeedback.PoseAngle else Config.Combat.HitFeedback.SecondPoseAngle
	local side=if pose.hits%2==1 then 1 else -1
	local limb=name~="Waist"
	local amount=Rules.Envelope(age-(if limb then Config.Combat.HitFeedback.LimbDelay else 0),duration,Config.Combat.HitFeedback.PosePeakSeconds)
	local scale=if name=="Neck" then -Config.Combat.HitFeedback.HeadScale elseif limb then -Config.Combat.HitFeedback.ArmScale else 1
	return CFrame.Angles(direction.Z*angle*amount*scale,Config.Combat.HitFeedback.TwistAngle*side*amount*scale,-direction.X*angle*amount*scale)
end
function Presentation.Apply(self: Presentation, now: number): ()
	for id, pose in self.poses do
		local root=pose.model.PrimaryPart
		local duration=if pose.hits==1 then Config.Combat.HitFeedback.PoseSeconds else Config.Combat.HitFeedback.SecondPoseSeconds
		local age=now-pose.started
		if not root or not pose.model.Parent or age>=duration or pose.model:GetAttribute("MotionState")=="Down" then
			self:Remove(id,pose.model.Parent~=nil and age>=duration); continue
		end
		if self.managed and self.managed(id, pose.model) then continue end
		for _, joint in pose.joints do
			if not joint.Parent or not joint.Enabled then continue end
			local offset = self:Sample(id, joint.Name, now)
			if not offset then continue end
			local base=joint.Transform
			local applied=offset*base
			joint.Transform=applied
			self.offsets[joint]={base=base,applied=joint.Transform,offset=offset}
		end
	end
end
function Presentation.Burst(self: Presentation, id: string, position: Vector3, direction: Vector3, final: boolean, started: number): ()
	local camera=workspace.CurrentCamera
	if not camera or (camera.CFrame.Position-position).Magnitude>Config.Combat.HitFeedback.EffectDistance then return end
	local effect: Effect? = nil
	for _, candidate in self.pool do if not candidate.active then effect=candidate; break end end
	if not effect and #self.pool<Config.Combat.HitFeedback.EffectPoolSize then
		local created = CreateParticleEffect(id, started, final)
		if created then
			table.insert(self.pool, created)
			effect = created
		end
	end
	if not effect then
		local oldest: Effect?=nil
		for _, candidate in self.pool do if not oldest or candidate.started<oldest.started then oldest=candidate end end
		effect=oldest
	end
	if not effect then return end
	-- LivingOrganismImpact 的发射面朝 Front，需沿攻击者方向取反使粒子迎面喷射。
	local outward=if direction.Magnitude>0.01 then -direction.Unit else -Vector3.zAxis
	local up=if math.abs(outward:Dot(Vector3.yAxis))>0.95 then Vector3.xAxis else Vector3.yAxis
	effect.host.CFrame=CFrame.lookAt(position,position+outward,up)
	effect.id=id
	effect.started=started
	effect.final=final
	effect.active=true
	EmitEffect(effect,if final then Config.Combat.HitFeedback.FinalEmitScale else 1)
end
function Presentation.UpgradeBurst(self: Presentation, id: string): ()
	for _, effect in self.pool do
		if effect.active and effect.id==id and not effect.final then
			effect.final=true
			EmitEffect(effect,0.5)
		end
	end
end
function Presentation.UpdateEffects(self: Presentation, now: number): ()
	for _, effect in self.pool do
		if not effect.active then continue end
		if now-effect.started>=effect.maxLifetime then
			effect.active=false
		end
	end
end
function Presentation.RestoreCamera(self: Presentation): ()
	local camera=self.camera
	-- Only undo our own last pose; a different camera owner may already have replaced it.
	if camera and self.cameraApplied and camera.CFrame==self.cameraApplied then camera.CFrame=camera.CFrame*self.cameraOffset:Inverse() end
	self.camera,self.cameraApplied,self.cameraOffset=nil,nil,CFrame.identity
end
function Presentation.Shake(self: Presentation, now: number, final: boolean, upgrade: boolean): ()
	if upgrade and self.shakeStarted then
		self.shakeFinal=final
		return
	end
	self.shakeStarted,self.shakeFinal=now,final
end
function Presentation.UpdateCamera(self: Presentation, now: number, enabled: boolean): ()
	if not enabled then self:ResetCamera(); return end
	local started=self.shakeStarted
	local camera=workspace.CurrentCamera
	if not started or not camera then return end
	local duration=if self.shakeFinal then Config.Combat.HitFeedback.FinalCameraSeconds else Config.Combat.HitFeedback.CameraSeconds
	local age=now-started
	if age<0 or age>=duration then self.shakeStarted=nil; return end
	local pulse=math.cos(age*Config.Combat.HitFeedback.CameraFrequency)*(1-age/duration)^2
	local angle=(if self.shakeFinal then Config.Combat.HitFeedback.FinalCameraAngle else Config.Combat.HitFeedback.CameraAngle)*pulse
	local offset=(if self.shakeFinal then Config.Combat.HitFeedback.FinalCameraOffset else Config.Combat.HitFeedback.CameraOffset)*pulse
	self.cameraOffset=CFrame.new(offset,offset*Config.Combat.HitFeedback.CameraVerticalScale,0)*CFrame.Angles(-angle,0,angle*Config.Combat.HitFeedback.CameraRollScale)
	self.camera=camera
	camera.CFrame=camera.CFrame*self.cameraOffset
	self.cameraApplied=camera.CFrame
end
function Presentation.ResetCamera(self: Presentation): ()
	self:RestoreCamera()
	self.shakeStarted=nil
end
function Presentation.Clear(self: Presentation): ()
	self:Restore()
	table.clear(self.poses)
	table.clear(self.cache)
	self:ResetCamera()
	for _, effect in self.pool do effect.host:Destroy() end
	table.clear(self.pool)
end
return Presentation
