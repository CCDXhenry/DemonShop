-- 在父关节局部轴合成动画、接触与冲击，按运动学掩码一次提交。
--!strict
local Adapter = require(script.Parent.JointAdapter)
local Spring = require(script.Parent.Spring)
local Contact = require(script.Parent.SoftContact)
local Mixer = {}
local LookHeadAngle = math.rad(40)
local LookWaistScale = 15/42
local LookHalfPeriod = 0.72

function Mixer.StreetLookYaw(signedStart: number, now: number): number
	local age = math.max(0, now - math.abs(signedStart))
	local direction = if signedStart < 0 then -1 else 1
	return math.sin(age / LookHalfPeriod * math.pi) * LookHeadAngle * direction
end
local order={"Root","Waist","Neck","LeftShoulder","RightShoulder","LeftElbow","RightElbow","LeftWrist","RightWrist",
	"LeftHip","RightHip","LeftKnee","RightKnee","LeftAnkle","RightAnkle"}
local function Rotation(v: Vector3): CFrame
	local angle=v.Magnitude
	return if angle>0.000001 then CFrame.fromAxisAngle(v/angle,angle) else CFrame.identity
end
function Mixer.Offset(space: CFrame, contact: Vector3, impact: Vector3, shift: Vector3, joint: Adapter.Joint): CFrame
	local rotation=Rotation(space:VectorToWorldSpace(contact))*Rotation(space:VectorToWorldSpace(impact))
	local axis,angle=rotation:ToAxisAngle()
	local vector=axis*angle
	local limit=joint.limit
	-- R15 局部轴中 Y 为骨骼扭转轴，(X, Z) 为摆动平面；先限制扭转与摆动，再限制合成角。
	if limit then
		local swing=Spring.Limit(Vector3.new(vector.X,0,vector.Z),math.rad(limit.cone))
		vector=Spring.Limit(swing+Vector3.yAxis*math.clamp(vector.Y,math.rad(limit.lower),math.rad(limit.upper)),math.rad(limit.cone))
	else
		vector=Spring.Limit(vector,math.rad(18))
	end
	return CFrame.new(space:VectorToWorldSpace(Spring.Limit(shift,0.16)))*Rotation(vector)
end
local function gesture(key:string,age:number): {[string]:CFrame}
	local a=CFrame.Angles
	local w=math.sin(age*5)
	if key=="IdleStretch" then return {RightShoulder=a(.3,0,2.65),LeftShoulder=a(.3,0,-2.65),Waist=a(.12,0,.08*w)}
	elseif key=="IdleAdjustCoat" then return {RightShoulder=a(.8,-.6,-.28),RightElbow=a(1.35+.18*w,0,0),Neck=a(-.16,0,0)}
	elseif key=="SocialWave" then return {RightShoulder=a(.26,0,2.1+.28*w),RightElbow=a(.55,0,.38*w)}
	elseif key=="SocialChat" then return {RightShoulder=a(.35+.18*w,0,.2),RightElbow=a(.75+.22*w,0,0),Neck=a(.09*w,0,0)}
	elseif key=="LeanWall" then return {Waist=a(.14,0,.1),RightShoulder=a(.55,-.55,0),RightElbow=a(1.35,0,0),LeftShoulder=a(.48,.52,0),LeftElbow=a(1.32,0,0)}
	elseif key=="InspectShop" then return {Neck=a(.095*w,0,.13),Waist=a(-.08,0,0)}
	elseif key=="InteractVending" then return {RightShoulder=a(1.16+.16*w,0,.12),RightElbow=a(.38,0,0),Waist=a(-.12+.12*w,0,0)}
	elseif key=="WitnessStepBack" or key=="SurpriseRise" then return {Waist=a(.24,0,0),LeftShoulder=a(.72,0,-.46),RightShoulder=a(.72,0,.46)}
	elseif key=="CowerLoop" then return {Neck=a(-.45,0,0),Waist=a(-.45,0,0),RightShoulder=a(1.7,0,.35),LeftShoulder=a(1.7,0,-.35),RightElbow=a(1.6,0,0),LeftElbow=a(1.6,0,0)}
	elseif key=="LimpRun" then return {Waist=a(-.17,0,-.13),RightShoulder=a(.55,-.5,0),RightElbow=a(1.15,0,0),RightKnee=a(-.25+.18*w,0,0)}
	elseif key=="SitBench" or key=="SitEnter" or key=="SitExit" then
		local k=if key=="SitBench" then 1 elseif key=="SitEnter" then math.min(1,age/.4) else math.max(0,1-age/.4)
		return {LeftHip=a(1.5*k,0,0),RightHip=a(1.5*k,0,0),LeftKnee=a((-1.5+.1*w)*k,0,0),RightKnee=a((-1.5-.1*w)*k,0,0),Waist=a(-.1*k,0,0)}
	elseif key=="HighFive" then
		local slap=math.sin(math.clamp(age/0.45,0,1)*math.pi)
		return {RightShoulder=a(.35+1.9*slap,0,.35+.2*w),RightElbow=a(.45-.25*slap,0,0),Waist=a(.06*slap,.14*slap,0),Neck=a(.08*slap,0,0)}
	elseif key=="Handshake" then
		local pump=math.sin(age*7.5)
		return {RightShoulder=a(.92+.14*pump,-.18,0),RightElbow=a(.62+.16*pump,0,0),Waist=a(-.06,0,0),Neck=a(-.06*pump,0,0)}
	elseif key=="GiveDirections" then
		return {RightShoulder=a(1.22+.12*w,-.12,.18),RightElbow=a(.18,0,0),LeftShoulder=a(.25,.1,-.12),Neck=a(.04,.16*w,0),Waist=a(0,.12,0)}
	elseif key=="Apologize" then
		local bow=math.sin(math.clamp(age/0.6,0,1)*math.pi)
		return {Waist=a(-.28*bow,0,0),Neck=a(-.22*bow,0,0),RightShoulder=a(.42,0,.38+.15*w),LeftShoulder=a(.42,0,-.38-.15*w),RightElbow=a(.95,0,0),LeftElbow=a(.95,0,0)}
	elseif key=="SharedObserve" then
		return {Neck=a(.08,.22*math.sin(age*2.6),0),Waist=a(-.06,.1*math.sin(age*2.6),0),RightShoulder=a(.35,.08,.12),RightElbow=a(.85,0,0)}
	elseif key=="BenchChat" then
		return {RightShoulder=a(.35+.16*w,0,.18),RightElbow=a(.78+.18*w,0,0),Neck=a(.06*w,.24*math.sin(age*2.2),0),Waist=a(0,.14*math.sin(age*1.4),0)}
	elseif key=="WaitCompanion" then
		return {RightShoulder=a(.32,0,1.65+.25*w),RightElbow=a(.55,0,.3*w),Neck=a(.04,.2*math.sin(age*2.8),0)}
	elseif key=="NearBumpApology" then
		local recoil=math.exp(-age*4.5)
		return {Waist=a(.26*recoil-.12*(1-recoil),0,0),LeftShoulder=a(.55*recoil,0,-.36),RightShoulder=a(.55*recoil,0,.36),RightElbow=a(.85,0,0),LeftElbow=a(.85,0,0)}
	elseif key=="VendingTap" then
		local tap=math.max(0,math.sin(age*11))
		return {RightShoulder=a(1.24+.22*tap,0,.08),RightElbow=a(.32+.28*tap,0,0),Waist=a(-.12+.06*tap,0,0)}
	elseif key=="BenchDozeWake" then
		if age < 1.8 then
			local nod=math.min(1,age/1.2)
			return {Neck=a(-.36*nod,0,.09*nod),Waist=a(-.12*nod,0,.05*nod)}
		end
		local jolt=math.exp(-(age-1.8)*5)
		return {Neck=a(.22*jolt,.28*math.sin((age-1.8)*5),0),Waist=a(.12*jolt,0,0),LeftShoulder=a(.35*jolt,0,-.22*jolt),RightShoulder=a(.35*jolt,0,.22*jolt)}
	elseif key=="SharedWitnessCarry" then
		return {RightShoulder=a(1.18,-.08,.22),RightElbow=a(.22,0,0),Waist=a(-.06,.12,0),Neck=a(.04,.16*math.sin(age*3.5),0)}
	elseif key=="IdleShrug" then
		local lift=math.sin(math.clamp(age/0.7,0,1)*math.pi)
		return {LeftShoulder=a(.28,0,-.72*lift),RightShoulder=a(.28,0,.72*lift),LeftElbow=a(1.15,0,0),RightElbow=a(1.15,0,0),Neck=a(.06,0,.18*lift)}
	end
	return {}
end

local function memoryPostureAccent(posture: string?): { [string]: CFrame }?
	local a = CFrame.Angles
	if posture == "Shy" then
		return { Waist = a(-0.10, 0, 0), LeftShoulder = a(0.10, 0, 0.08), RightShoulder = a(0.10, 0, -0.08), Neck = a(-0.07, 0, 0) }
	elseif posture == "Wary" then
		return { Waist = a(-0.05, 0, 0), LeftShoulder = a(0.06, 0, 0.05), RightShoulder = a(0.06, 0, -0.05) }
	elseif posture == "Yield" then
		return { Waist = a(-0.04, 0, 0.06), Neck = a(-0.03, 0, 0) }
	end
	return nil
end

local function gaitAccent(gait: string, expr: string, age: number): { [string]: CFrame }?
	local scale = if expr == "Exaggerated" then 1.0 elseif expr == "Expressive" then 0.6 else 0.25
	local a = CFrame.Angles
	local s = math.sin(age * 4.5)
	local c = math.cos(age * 2.25)
	if gait == "WalkSleepy" then
		return { Neck = a(-0.14 * scale + 0.06 * scale * c, 0, 0.05 * scale * s), Waist = a(-0.08 * scale, 0, 0.04 * scale * s) }
	elseif gait == "WalkHandsBack" then
		return { Waist = a(0.04 * scale, 0, 0.05 * scale * s), Neck = a(0.03 * scale, 0.05 * scale * c, 0) }
	elseif gait == "WalkPocket" then
		return { Waist = a(-0.04 * scale, 0.05 * scale * s, 0), LeftShoulder = a(0, 0, -0.04 * scale), RightShoulder = a(0, 0, 0.04 * scale) }
	elseif gait == "WalkCurious" then
		return { Neck = a(0.04 * scale, 0.22 * scale * s, 0.06 * scale * s), Waist = a(-0.05 * scale, 0.08 * scale * s, 0) }
	elseif gait == "WalkShy" then
		return { Waist = a(-0.09 * scale, 0, 0), LeftShoulder = a(0.08 * scale, 0, 0.07 * scale), RightShoulder = a(0.08 * scale, 0, -0.07 * scale), Neck = a(-0.06 * scale, -0.14 * scale * math.max(0, c), 0) }
	elseif gait == "WalkSocial" then
		return { Waist = a(0.03 * scale, 0.09 * scale * s, 0), RightShoulder = a(0.08 * scale * s, 0, 0.09 * scale), LeftShoulder = a(-0.06 * scale * s, 0, -0.06 * scale) }
	elseif gait == "WalkConfident" then
		return { Neck = a(0.08 * scale, 0, 0), Waist = a(0.06 * scale, 0.11 * scale * s, 0), LeftShoulder = a(0.09 * scale * s, 0, -0.08 * scale), RightShoulder = a(-0.09 * scale * s, 0, 0.08 * scale) }
	elseif gait == "WalkBrisk" then
		return { Waist = a(-0.11 * scale, 0.08 * scale * math.sin(age * 6.5), 0), Neck = a(0.07 * scale, 0, 0) }
	end
	return { Waist = a(0, 0.05 * scale * s, 0) }
end

function Mixer.Commit(joints: Adapter.Map, sources: Adapter.Map, mask: {[string]: boolean}, root: CFrame,
	contact: Contact.State?, impacts: {[string]: Vector3}?, shift: Vector3, legacy: ((string)->CFrame?)?, step: number,
	history: {[string]: CFrame}, dt: number, speedLimit: number, lookYaw: number?, limp: boolean?, variant: string?, age: number?,
	gaitKey: string?, expressiveness: string?, gaitAge: number?, memoryPosture: string?)
	local extra=if variant then gesture(variant,age or 0) else nil
	local accent = if not extra and not limp and gaitKey and expressiveness then gaitAccent(gaitKey, expressiveness, gaitAge or 0) else nil
	local posture = if not extra and not limp and memoryPosture then memoryPostureAccent(memoryPosture) else nil
	local maxAngle = speedLimit * math.clamp(dt, 0, 0.1)
	for _,name in order do
		local source,joint=sources[name],joints[name]
		mask[name]=not Adapter.IsKinematic(source)
		if mask[name] then joint.submissions=0; history[name]=nil; continue end
		local spring=contact and contact.springs[name]
		local hit=impacts and impacts[name]
		local offset=if legacy then legacy(name) else nil
		if spring or hit or (name=="Root" and shift.Magnitude>0) then
			local space=(source.parent.CFrame*source.c0):ToObjectSpace(root)
			local mixed=Mixer.Offset(space,if spring then spring.Position else Vector3.zero,hit or Vector3.zero,
				if name=="Root" then shift else Vector3.zero,joint)
			offset=if offset then mixed*offset else mixed
		end
		if extra and extra[name] then offset=(offset or CFrame.identity)*extra[name] end
		if accent and accent[name] then offset=(offset or CFrame.identity)*accent[name] end
		if posture and posture[name] then offset=(offset or CFrame.identity)*posture[name] end
		if limp then
			local guard = if name=="RightElbow" then CFrame.Angles(1.05,0,0)
				elseif name=="RightShoulder" then CFrame.Angles(0.5,0,-0.35)
				elseif name=="Waist" then CFrame.Angles(-0.18,0,-0.12)
				elseif name=="RightKnee" then CFrame.Angles(-0.26,0,0) else nil
			if guard then offset = (offset or CFrame.identity)*guard end
		end
		if lookYaw and lookYaw ~= 0 and (name == "Neck" or name == "Waist") then
			local axis = source.c0:VectorToObjectSpace(Vector3.yAxis)
			local look = CFrame.fromAxisAngle(axis, lookYaw * (if name == "Neck" then 1 else LookWaistScale))
			offset = if offset then offset * look else look
		end
		if not legacy and (offset or history[name]) then
			local previous=history[name] or CFrame.identity
			local target=offset or CFrame.identity
			-- 相同偏移无需重新分解旋转，仍逐关节提交当帧的动画基姿。
			if previous ~= target then
				local from, to = previous.Rotation, target.Rotation
				local _, angle = (from:Inverse() * to):ToAxisAngle()
				local fraction = maxAngle / math.max(angle, 0.000001)
				if fraction < 1 then
					offset = CFrame.new(target.Position) * from:Lerp(to, fraction)
				end
			end
			if offset then history[name]=offset else history[name]=nil end
		end
		Adapter.Commit(joint,Adapter.Read(source),offset,step)
	end
end
return Mixer
