-- Lune 离线回归，服务边界与支撑物为替身，预算、FK、交接执行生产代码。
local R = require("@lune/roblox")
local Vector3,CFrame,Enum = R.Vector3,R.CFrame,R.Enum
local Layout = require("./CarryLayoutRules")
local Physics = require("./PhysicsConfig")
local Config = Physics.ClientCarry
local Spring = require("./CarrySpring")
local supports = {}
local Players = {LocalPlayer={UserId=999}}
function Players:GetPlayerByUserId(id)
	return {Character={FindFirstChild=function(_,name)
		if name=="UpperTorso" then return supports[id] end
	end}}
end
local calls = 0
local workspace = {CurrentCamera={CFrame=CFrame.identity,FieldOfView=70,ViewportSize=R.Vector2.new(1920,1080)}}
function workspace:BulkMoveTo(parts,frames,mode)
	calls+=1
	assert(mode==Enum.BulkMoveMode.FireCFrameChanged and #parts==#frames)
	local seen={}
	for i,part in parts do
		assert(not seen[part])
		seen[part]=true
		part.CFrame=frames[i]
	end
end
-- INSERT MOTION
local function visible(part,value) part.hidden=value==1 end
local function resolve(id) return supports[tonumber(id)] end
local batch = Motion.new()
local rigs,items={},{}
for n=1,6 do
	supports[n]={CFrame=CFrame.new(n,0,-20),IsA=function() return true end}
	for layer=0,19 do
		local i=#items+1
		local slot={layer=layer,level=1,offset=CFrame.new(0,layer,0),started=0,duration=1,from=CFrame.identity,
			brute=if n>4 then tostring(n) else nil}
		items[i]={id=tostring(i),holder=if n<=4 then n else nil,carrySlot=slot}
		local links={}
		for k=1,3 do
			links[k]={part={},parent=k-1,before=CFrame.identity,after=CFrame.new(0,1,0),
				sag=if k==2 then 0.5 else 0,swing=0.2,bend=if k==2 then Vector3.new(0.1,0,0) else Vector3.zero,shell=k==3}
		end
		rigs[i]={links=links,visible=false,tier=2,phase=i}
	end
end
local function step(frame,mobile,hide,count)
	calls=0
	for i=1,count do Motion.Collect(batch,rigs[i],items[i],frame,10,1/60,resolve,nil) end
	Motion.Flush(batch,frame,10,1/60,mobile,hide,visible)
	assert(calls<=1 and batch.stats.promotions<=1 and #batch.parts==0 and #batch.entries==0)
	return batch.stats
end
for i=1,40 do step(i,false,false,120) end
local stats=batch.stats
assert(stats.carriers==6 and stats.t0==16 and stats.t1==48 and stats.t2==56)
assert(stats.parts<360 and stats.calls==1)
stats=step(41,true,false,120)
assert(stats.t0==8 and stats.t1==24 and stats.t2==88)
supports[1].CFrame=CFrame.new(0,0,45)
assert(step(42,true,false,120).culled==20 and rigs[1].links[1].part.hidden)
supports[1].CFrame=CFrame.new(0,0,-105)
step(43,true,false,120)
local links=rigs[1].links
assert(not links[1].part.hidden and links[1].part.CFrame.Position.Z==-105)
assert((links[3].part.CFrame.Position-(links[2].part.CFrame*CFrame.new(0,1,0)).Position).Magnitude<0.001)
assert(step(44,true,true,120).culled==120 and calls==0)
assert(step(45,true,false,80).carriers==4)
assert(step(46,true,false,0).carriers==0 and calls==0)

-- 验证第一人称下本地玩家扛 NPC 全隐藏、拾取后半段平滑淡出、落位隐藏与脱手恢复可见。
local function alphaVisible(part,value)
	part.alpha = value
	part.hidden = value >= 1
end
local fpSupport = {CFrame=CFrame.new(0,0,-10),IsA=function() return true end}
supports[999] = fpSupport
local fpLinks = {}
for k=1,3 do
	fpLinks[k]={part={alpha=0,hidden=false},parent=k-1,before=CFrame.identity,after=CFrame.new(0,1,0),
		sag=0,swing=0,bend=Vector3.zero,shell=false,shadow=true}
end
local fpRig = {links=fpLinks,visible=false,tier=2,phase=1}
local fpSlot = {layer=0,level=1,offset=CFrame.identity,started=10,duration=1,from=CFrame.identity,lift=true}
local fpItem = {id="fp1",holder=999,carrySlot=fpSlot}
-- 拾取前半段保持完全可见
Motion.Collect(batch,fpRig,fpItem,100,10.25,1/60,resolve,nil)
Motion.Flush(batch,100,10.25,1/60,false,false,alphaVisible)
assert(fpLinks[1].part.alpha==0 and fpRig.visible==true)
-- 拾取后半段平滑淡出（0.75 时 t=0.75 -> fade=0.5 -> smoothstep=0.5）
Motion.Collect(batch,fpRig,fpItem,101,10.75,1/60,resolve,nil)
Motion.Flush(batch,101,10.75,1/60,false,false,alphaVisible)
assert(math.abs(fpLinks[1].part.alpha-0.5)<0.001 and fpRig.visible==true)
-- 落位后完全隐藏并关闭阴影
Motion.Collect(batch,fpRig,fpItem,102,11.0,1/60,resolve,nil)
Motion.Flush(batch,102,11.0,1/60,false,false,alphaVisible)
assert(fpLinks[1].part.alpha==1 and fpRig.visible==false and fpLinks[1].part.CastShadow==false)
-- 放下/脱手瞬间立即恢复可见
fpSlot.lift = false
fpSlot.drop = Vector3.new(0,0,-12)
Motion.Collect(batch,fpRig,fpItem,103,11.05,1/60,resolve,nil)
Motion.Flush(batch,103,11.05,1/60,false,false,alphaVisible)
assert(fpLinks[1].part.alpha==0 and fpRig.visible==true)
supports[999] = nil

-- 构造标准关节树，验证每个零件只入队一次，面壳跟随本帧头部。
local parts,map={},{}
local function part(name,y)
	local object={Name=name,CastShadow=true,CFrame=CFrame.new(0,y,0),IsA=function(_,class) return class=="BasePart" end}
	function object:GetAttribute() return self.CFrame end
	table.insert(parts,object)
	return object
end
local root,lower,upper,head=part("HumanoidRootPart",0),part("LowerTorso",1),part("UpperTorso",2),part("Head",3)
local shell=part("FaceShell",3.1)
local function joint(name,parent,child) map[name]={parent=parent,child=child,c0=CFrame.identity,c1=CFrame.identity} end
joint("Root",root,lower)
joint("Waist",lower,upper)
joint("Neck",upper,head)
for _,side in {"Left","Right"} do
	local arm,forearm,hand=part(side.."Arm",2),part(side.."Forearm",1),part(side.."Hand",0)
	local thigh,leg,foot=part(side.."Thigh",1),part(side.."Leg",0),part(side.."Foot",-1)
	joint(side.."Shoulder",upper,arm)
	joint(side.."Elbow",arm,forearm)
	joint(side.."Wrist",forearm,hand)
	joint(side.."Hip",lower,thigh)
	joint(side.."Knee",thigh,leg)
	joint(side.."Ankle",leg,foot)
end
rigs[1]=Motion.Build({PrimaryPart=root,GetDescendants=function() return parts end},map,1)
supports[1].CFrame=CFrame.new(0,0,-10)
assert(step(47,false,false,1).parts==17)
assert((shell.CFrame.Position-(head.CFrame*CFrame.new(0,0.1,0)).Position).Magnitude<0.001)

-- 以胸腔为参考系验证实际四肢摆幅，整具平移或旋转不能使本测试通过。
local hand,foot = map.LeftWrist.child,map.LeftAnkle.child
local function relative(part)
	return upper.CFrame:PointToObjectSpace(part.CFrame.Position)
end
items[1].carrySlot.offset=CFrame.Angles(0,0,math.pi/2)
for i=48,150 do step(i,false,false,1) end
assert(hand.CFrame.Position.Y < upper.CFrame.Position.Y-0.6)
assert(foot.CFrame.Position.Y < upper.CFrame.Position.Y-0.6)
local function sample(first,last,moving)
	local handMin,handMax,footMin,footMax=math.huge,-math.huge,math.huge,-math.huge
	for i=first,last do
		if moving then supports[1].CFrame+=Vector3.new(0,0,-0.16) end
		step(i,false,false,1)
		local h,f=relative(hand).Z,relative(foot).Z
		handMin,handMax=math.min(handMin,h),math.max(handMax,h)
		footMin,footMax=math.min(footMin,f),math.max(footMax,f)
	end
	return handMax-handMin,footMax-footMin
end
sample(151,180,true)
local walkHand,walkFoot=sample(181,270,true)
local stopHand,stopFoot=sample(271,295,false)
sample(296,390,false)
local restHand,restFoot=sample(391,410,false)
assert(walkHand>0.35 and walkFoot>0.35,"no independent gait")
assert(stopHand>0.05 and stopFoot>0.05,"no braking response")
assert(restHand<0.01 and restFoot<0.01,"springs did not settle")
print("Carry relative hand/foot travel",walkHand,walkFoot,stopHand,stopFoot,restHand,restFoot)

local Carry,CarryLayoutRules,Stack={},Layout,Physics.CarryStack
Config=Physics
local function noop() end
local Ragdoll,BodyPlacementMarkers={SetMode=noop},{RestoreModel=noop}
local ClearRelease,SetOwner=noop,noop
local function BuildCarryJitter() return CFrame.identity end
local clock=0
function workspace:GetServerTimeNow() return clock end
-- INSERT CARRY
local torso={Name="UpperTorso",CFrame=CFrame.new(0,2,0),IsA=function() return true end,GetAttribute=function() return true end}
local pivots=0
local model={Parent=true,GetPivot=function() return CFrame.identity end,
	FindFirstChild=function(_,name) if name=="UpperTorso" then return torso end end,
	GetDescendants=function() return {torso} end,
	PivotTo=function(_,pose) pivots+=1 torso.CFrame=pose*torso.CFrame end}
local item={model=model,kind="Body",version=1}
local support=supports[2]
assert(Carry.SetSlot(item,support,Vector3.one,1,0,clock,nil))
assert(not torso.CanQuery and Carry.LogicalTorso(item).Position.Y==2)
clock=3
support.CFrame=CFrame.new(100,0,10)
local target=support.CFrame*Layout.SlotOffset(1,0,Vector3.one)
assert((Carry.LogicalTorso(item).Position-target.Position).Magnitude<0.001 and pivots==0)
assert(not Carry.SetSlot(item,support,Vector3.one,1,0,clock,nil))
assert(Carry.SetSlot(item,support,Vector3.one,3,1,clock,nil) and item.version==2)
assert((Carry.LogicalTorso(item).Position-target.Position).Magnitude<0.001)
clock=5
local release=Carry.LogicalTorso(item)
Carry.Detach(item)
assert(pivots==1 and torso.CanQuery and not item.carrySlot and not item.carrySupport)
assert((torso.CFrame.Position-release.Position).Magnitude<0.001)
-- 锁清理先删去前一个成员后，保留成员仍须重新编号并驱动增量。
local function ResolveBruteCarrySupport() return support,Vector3.one,3 end
-- INSERT VALIDATE
model.PrimaryPart=torso
model.SetAttribute=noop
support.Parent=true
item.location="BruteCarried"
Carry.SetSlot(item,support,Vector3.one,3,1,clock,"brute")
local host,agent={items={kept=item}},{carryingIds={"kept"},id="brute"}
assert(ValidateCarryingIds(host,{},agent) and item.carrySlot.layer==0)
assert(not ValidateCarryingIds(host,{},agent))
local drop=Vector3.new(12,3,-1)
Carry.SetSlot(item,support,Vector3.one,3,2,clock,"brute")
Carry.SetSlot(item,support,Vector3.one,3,2,clock,"brute",drop,0.5)
clock=6
assert((Carry.LogicalTorso(item).Position-drop).Magnitude<0.001)
print("PASS: client carry 6x20, budgets, culling, FK, restack, detach and brute drop")
