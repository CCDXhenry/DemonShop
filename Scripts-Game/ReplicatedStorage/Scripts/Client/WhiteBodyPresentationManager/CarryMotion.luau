-- 全部玩家与打手共用搬运预算，重力和惯性驱动的正向运动学只提交当帧矩阵。
--!strict
local Shared = script.Parent.Parent.Parent.Shared
local Layout = require(Shared.CarryLayoutRules)
local Types = require(Shared.GameTypes)
local Config = require(Shared.PhysicsConfig).ClientCarry
local Adapter = require(script.Parent.JointAdapter)
local Spring = require(script.Parent.Spring)
local Players = game:GetService("Players")
local Motion = {}

type Link = {
	part: BasePart, parent: number, before: CFrame, after: CFrame, bend: Vector3, sag: number, swing: number,
	spring: Spring.State?, shell: boolean, shadow: boolean,
}
export type Rig = {
	links: {Link}, visible: boolean, tier: number, outer: boolean?, phase: number, last: number?, faded: boolean?,
}
type Carrier = {
	frame: CFrame, velocity: Vector3, sway: Vector3, stride: number, gait: number, distance: number, visible: boolean,
	top: number, step: number, support: BasePart?,
}
type Entry = {rig: Rig, slot: Types.CarrySlot, carrier: Carrier, score: number, id: string, tremor: CFrame?, isLocalCarrier: boolean}
export type Batch = {
	carriers: {[string | number]: Carrier}, entries: {Entry}, parts: {BasePart}, frames: {CFrame},
	stats: {[string]: number},
}

function Motion.new(): Batch
	return {carriers={}, entries={}, parts={}, frames={}, stats={}}
end

local function Rest(part: BasePart, root: BasePart): CFrame
	local pose = part:GetAttribute("RestPose")
	return if typeof(pose) == "CFrame" then pose else root.CFrame:ToObjectSpace(part.CFrame)
end

function Motion.Build(model: Model, map: Adapter.Map, phase: number): Rig
	local root = assert(model.PrimaryPart)
	local links: {Link} = {}
	local indices: {[BasePart]: number} = {}
	local function Add(part: BasePart, parent: BasePart?, before: CFrame, bend: Vector3, sag: number?, swing: number?)
		local rest = if parent then Rest(parent,root):ToObjectSpace(Rest(part,root)) else CFrame.identity
		table.insert(links, {part=part, parent=if parent then assert(indices[parent]) else 0,
			before=before, after=before:Inverse()*rest, bend=bend, sag=sag or 0, swing=swing or 0, shell=part.Name=="FaceShell", shadow=part.CastShadow})
		indices[part] = #links
		part.Anchored = true
	end
	Add(map.Waist.child,nil,CFrame.identity,Vector3.zero)
	Add(map.Waist.parent,map.Waist.child,CFrame.new(map.Waist.c1.Position),Vector3.zero,0.16,0.06)
	Add(root,map.Waist.parent,CFrame.identity,Vector3.zero)
	-- 仅取关节枢轴，旋转在身体局部轴上施加，避免不同模板的 C0 朝向翻转重力。
	local function Joint(name: string, bend: Vector3, sag: number, swing: number)
		local j = map[name]
		Add(j.child,j.parent,CFrame.new(j.c0.Position),bend,sag,swing)
	end
	Joint("Neck",Vector3.new(-0.08,0,0),-0.38,-0.12)
	for _, side in {"Left","Right"} do
		local sign = if side=="Left" then -1 else 1
		Joint(side.."Shoulder",Vector3.new(0.36,0,-sign*0.09),0.93,sign*0.32)
		Joint(side.."Elbow",Vector3.new(0.32,0,0),0.24,sign*0.14)
		Joint(side.."Wrist",Vector3.new(-0.09,0,0),0.12,sign*0.09)
		Joint(side.."Hip",Vector3.new(0.22,0,-sign*0.06),0.47,-sign*0.26)
		Joint(side.."Knee",Vector3.new(-0.42,0,0),0.17,-sign*0.12)
		Joint(side.."Ankle",Vector3.new(-0.08,0,0),0.08,-sign*0.06)
	end
	local mounts: {[BasePart]: BasePart} = {}
	for _, node in model:GetDescendants() do
		if node:IsA("WeldConstraint") then
			local a,b = node.Part0,node.Part1
			if a and b then
				if indices[a] then mounts[b]=a elseif indices[b] then mounts[a]=b end
			end
			node:Destroy()
		end
	end
	for _, node in model:GetDescendants() do
		if node:IsA("BasePart") and not indices[node] then
			local parent = if node.Name=="FaceShell" then map.Neck.child else mounts[node] or map.Waist.child
			Add(node,parent,CFrame.identity,Vector3.zero)
		end
	end
	return {links=links,visible=true,tier=2,phase=phase}
end

local function InFrame(camera: Camera, point: Vector3): boolean
	local p = camera.CFrame:PointToObjectSpace(point)
	local size = camera.ViewportSize
	local y = math.tan(math.rad(camera.FieldOfView)*0.5)
	local x = y*size.X/math.max(1,size.Y)
	-- 覆盖高层堆叠和横向伸出的四肢，球面到各平面的有符号距离。
	local radius = 14
	return p.Z <= radius and math.abs(p.X)+p.Z*x <= radius*math.sqrt(1+x*x)
		and math.abs(p.Y)+p.Z*y <= radius*math.sqrt(1+y*y)
end

local function Sample(previous: Carrier?, support: BasePart?, step: number, dt: number): Carrier
	local frame = if support then support.CFrame else CFrame.identity
	local velocity, sway = Vector3.zero,Vector3.zero
	local stride, gait = 0, 0
	if previous and previous.step==step-1 and support and previous.support==support and dt>0 and dt<0.15 then
		local delta = frame.Position-previous.frame.Position
		if delta.Magnitude<10 then
			velocity = previous.velocity:Lerp(delta/dt,1-math.exp(-14*dt))
			-- 步相按实际水平位移推进，匀速行走也会激励四肢，停车后由弹簧自然衰减。
			local speed = Vector3.new(velocity.X,0,velocity.Z).Magnitude
			stride = (previous.stride + math.min(speed,22)*dt*0.78) % (2*math.pi)
			gait = math.sin(stride)*math.clamp((speed-0.5)/9,0,1)
			local accel = frame:VectorToObjectSpace((velocity-previous.velocity)/dt)
			local _,yaw = previous.frame:ToObjectSpace(frame):ToOrientation()
			local target = Spring.Limit(Vector3.new(accel.Z*0.006,-yaw/dt*0.08,-accel.X*0.006),0.55)
			sway = previous.sway:Lerp(target,1-math.exp(-10*dt))
		end
	end
	local camera = workspace.CurrentCamera
	return {frame=frame, velocity=velocity, sway=sway, stride=stride, gait=gait, step=step, support=support, top=0,
		distance=if camera then (frame.Position-camera.CFrame.Position).Magnitude else 0,
		visible=support~=nil and (not camera or InFrame(camera,frame.Position))}
end

function Motion.Collect(batch: Batch, rig: Rig, item: Types.ItemView, step: number, now: number, dt: number,
	resolveBrute: (string,number)->BasePart?, tremor: CFrame?)
	local slot = assert(item.carrySlot)
	local holderId = item.holder or slot.holderUserId
	local key: string | number = slot.brute or holderId or ""
	local carrier = batch.carriers[key]
	if not carrier or carrier.step~=step then
		local support: BasePart? = nil
		if slot.brute then
			support = resolveBrute(slot.brute,slot.level)
		elseif holderId then
			local player = Players:GetPlayerByUserId(holderId)
			local character = player and player.Character
			if character then
				local rack = character:FindFirstChild("CarryBackRig")
				local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart")
				if slot.level>=2 then
					if rack and rack:IsA("Model") then support=rack.PrimaryPart end
				elseif torso and torso:IsA("BasePart") then support=torso end
			end
		end
		carrier = Sample(carrier,support,step,dt)
		batch.carriers[key]=assert(carrier)
	end
	carrier.top=math.max(carrier.top,slot.layer)
	local isLocalCarrier = slot.brute == nil and holderId == Players.LocalPlayer.UserId
	local moving = now < slot.started+slot.duration
	local score = carrier.distance - (if moving then 250 else 0) - (if holderId==Players.LocalPlayer.UserId then 35 else 0)
		- (if rig.tier==0 then Config.Margin else 0)
	table.insert(batch.entries,{rig=rig,slot=slot,carrier=carrier,score=score,id=item.id,tremor=tremor,isLocalCarrier=isLocalCarrier})
end

local function Pose(batch: Batch, entry: Entry, now: number, dt: number)
	local rig,slot,c = entry.rig,entry.slot,entry.carrier
	local sway = if rig.tier==2 then Vector3.zero else c.sway
	local loose = if slot.level<=2 then 1 else 0.43
	local gait = if rig.tier==2 then 0 else c.gait*loose
	local base = Layout.Torso(slot,c.frame,now)
	local chest = base*CFrame.Angles(sway.X*0.32,sway.Y*0.32,sway.Z*0.32+gait*0.065)
	-- 局部 -Y 为肢体伸展方向，头部方向相反。重力随槽位倾角变化。
	local down = chest:VectorToObjectSpace(-Vector3.yAxis)
	local gravity = Vector3.new(-down.Z,0,down.X)*loose
	local impact = 0
	if slot.lift or slot.drop then
		local t = (now-slot.started)/math.max(slot.duration,0.001)
		if t>=0 and t<1 then impact = math.sin(t*math.pi*2)*0.45 end
	end
	local start = #batch.frames
	for i,link in rig.links do
		local frame = chest
		if link.parent>0 then
			local delta = CFrame.identity
			if link.shell then
				delta = entry.tremor or CFrame.identity
			elseif link.sag~=0 then
				local target = gravity*(link.sag*(1-impact)) + sway*(link.sag*1.25)
					+ Vector3.new(gait*link.swing,0,0)
				local angle = target
				if rig.tier==0 then
					local spring: Spring.State = link.spring or Spring.new(1.55+(i%5)*0.21,0.42,1.42,10)
					if not link.spring then
						if now>=slot.started+slot.duration then spring:Reset(target) end
						link.spring = spring
					end
					spring.Target = target
					angle = spring:Step(dt)
				else
					link.spring=nil
				end
				angle += link.bend
				delta = CFrame.Angles(angle.X,angle.Y,angle.Z)
			end
			frame = batch.frames[start+link.parent]*link.before*delta*link.after
		end
		batch.parts[start+i],batch.frames[start+i] = link.part,frame
	end
end

local function CompareEntry(a: Entry, b: Entry): boolean
	return if a.score == b.score then a.id < b.id else a.score < b.score
end

function Motion.Flush(batch: Batch, step: number, now: number, dt: number, mobile: boolean, hide: boolean,
	setVisibility: (BasePart,number)->())
	local entries,stats = batch.entries,batch.stats
	local fine = if mobile then Config.MobileFine else Config.DesktopFine
	local shared = if mobile then Config.MobileShared else Config.DesktopShared
	local promotions,carriers,culled = 0,0,0
	for key,c in batch.carriers do
		if c.step~=step then batch.carriers[key]=nil else carriers+=1 end
	end
	for _, e in entries do
		local rig,c = e.rig,e.carrier
		local outer = not e.isLocalCarrier and e.slot.layer>=c.top-1
		if outer then e.score-=24 end
		if rig.outer~=outer then
			rig.outer=outer
			for _,link in rig.links do link.part.CastShadow=outer and link.shadow end
		end
	end
	table.sort(entries, CompareEntry)
	local t0,t1,t2 = 0,0,0
	for _,e in entries do
		local rig,c,slot = e.rig,e.carrier,e.slot
		local moving = now<slot.started+slot.duration
		local isLocalLift = e.isLocalCarrier and slot.lift==true and not slot.drop and moving
		local isLocalDrop = e.isLocalCarrier and slot.drop~=nil
		local show: boolean
		if hide then
			show = false
		elseif e.isLocalCarrier then
			show = (isLocalLift or isLocalDrop) and c.support~=nil
		else
			show = c.support~=nil and (c.visible or moving)
		end
		local refresh = rig.last~=slot.started or show~=rig.visible
		local fadeAlpha: number? = nil
		if show then
			local t = math.clamp((now-slot.started)/math.max(slot.duration,0.001),0,1)
			if isLocalLift then
				local fade = math.clamp((t-0.5)/0.5,0,1)
				fadeAlpha = fade*fade*(3-2*fade)
			end
			if slot.overflowRecycle then
				local recycleFade = math.clamp((t-0.55)/0.45,0,1)
				local recycleSmooth = recycleFade*recycleFade*(3-2*recycleFade)
				fadeAlpha = if fadeAlpha then math.max(fadeAlpha,recycleSmooth) else recycleSmooth
			end
		end
		if show~=rig.visible then
			rig.visible=show
			if not show then
				rig.faded=false
				for _,link in rig.links do setVisibility(link.part,1) end
			elseif fadeAlpha==nil then
				rig.faded=false
				for _,link in rig.links do setVisibility(link.part,0) end
			end
		elseif show and fadeAlpha==nil and rig.faded then
			rig.faded=false
			for _,link in rig.links do setVisibility(link.part,0) end
		end
		if not show then
			rig.tier=2
			culled+=1
			continue
		end
		if fadeAlpha~=nil then
			rig.faded=true
			for _,link in rig.links do setVisibility(link.part,fadeAlpha) end
			if slot.overflowRecycle and now>=slot.started+slot.duration then
				continue
			end
		end
		local old = rig.tier
		if t0<fine and c.distance<=Config.Near+(if old==0 then Config.Margin else 0)
			and (old==0 or promotions<Config.Promotions) then
			if old~=0 then promotions+=1 end
			rig.tier=0
			t0+=1
		elseif t1<shared and c.distance<=Config.Far+(if old<=1 then Config.Margin else 0) then
			rig.tier=1
			t1+=1
		else
			rig.tier=2
			t2+=1
			if not refresh and not moving and old==2 and (step+rig.phase)%Config.Stride~=0 then continue end
		end
		rig.last=slot.started
		Pose(batch,e,now,dt)
	end
	stats.carriers,stats.culled,stats.total=carriers,culled,#entries
	stats.t0,stats.t1,stats.t2,stats.promotions=t0,t1,t2,promotions
	stats.parts,stats.calls=#batch.parts,0
	if #batch.parts>0 then
		workspace:BulkMoveTo(batch.parts,batch.frames,Enum.BulkMoveMode.FireCFrameChanged)
		stats.calls=1
	end
	table.clear(batch.parts)
	table.clear(batch.frames)
	table.clear(entries)
end

return Motion
