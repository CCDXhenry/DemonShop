-- 正式客户端方法回归：退出端点、输入冻结、帧内顺序、外层浇灌及重生清理。
local R=require('@lune/roblox')
local C=R.CFrame
local Rotation=require('./PaintRotation')
local Client=require('./PaintClientLifecycle')
local Upload=require('./VisualUpload')
local Net=require('./VisualNet')
local B=require('./PaintClientBoundary')
local Config=require('./GameConfig')
local count=0
local function check(v,m) assert(v,m);count+=1 end
local function client()
 local log={}
 local textLog={}
 local sacrificed={}
 local view={curved=nil,budgetReached=false,sacrifices=sacrificed,activated={},bursts=0,drawReturn=1}
 function view:Update() table.insert(log,'raster') end
 function view:Drain() return {} end
 function view:IsReady() return true end
 function view:DrawLocal() return self.drawReturn end
 function view:SetTotem() end
 function view:SetAlwaysVisible() end
 function view:ActivateAll(id,withFlash) self.activated[id]=withFlash; table.insert(log,'activate-all:'..tostring(id)) end
 function view:PlayCompleteBurst(id) self.bursts+=1; table.insert(log,'complete-burst:'..tostring(id)) end
 function view:SetSacrifice(id,brightness,fade) sacrificed[id]={brightness=brightness,fade=fade} end
 function view:ClearSacrifice(id) sacrificed[id]=nil; table.insert(log,'clear-sacrifice:'..tostring(id)) end
 function view:SetAssistEffect() end
 local glowCount=0
 local tremorCalls=0
 local c=setmetatable({
  paintId='body',session='session',visualClosing=false,visualUpload=Upload.new(),
  drawing=false,finishPaint=false,pointer=R.Vector2.new(800,900),paintSamples={},
  angularSpeed=1,lastPaint=B.time,paintSequence=0,lastPaintSound=0,visualGesture=0,
  orientation=C.Angles(.3,.2,0),sentOrientation=C.identity,touch=nil,
  bodies={
   GetPaintModel=function() return nil end,
   GetVisualPart=function() return nil end,
   GetAltarModel=function() return nil end,
   GetAltarRuneState=function() return nil, nil end,
   IsAltarTossing=function() return false end,
   Fly=function() end,
  },
  view=view,items={},synced=true,lastFrame=B.time,lastSync=B.time,lastHint=B.time,messageEnds=100,
  localProgress=0,localArea=0,localTotalArea=0,localTotemCovered={},localTotemCoveredCount=0,
  paintTotemId=nil,completeRitualEnds=nil,sigilFlash=nil,paintFlipped=false,
  hiddenPlayerParts={},altarFx={Step=function() return false end},
  presentation={
   flipped=false,flipping=false,tremorCalls=0,
   CapturePose=function() return nil end,
   IsFlipping=function(p) return p.flipping==true end,
   StartTremor=function(p) p.tremorCalls+=1; tremorCalls+=1; table.insert(log,'tremor') end,
   SetFlipped=function(p,f,anim) p.flipped=f; p.flipping=(f and anim==true); if not p.flipping then p.targetOrientation=Rotation.FlatOrientation(f) end end,
  },
  paintCamera={
   ready=true,follow=nil,
   Exit=function(cam) cam.follow=nil; table.insert(log,'camera-exit') end,
   FollowToss=function(cam,ends,target) cam.follow={ends=ends,target=target}; table.insert(log,'camera-follow') end,
  },
  textLog=textLog,
  Text=function(_,name,desc) textLog[name]=desc end,
  ui={glows=0,SetPainting=function() end,UpdatePointer=function() end,SetProgress=function() end,Refresh=function() end,TriggerBrushGlow=function(u) u.glows+=1; glowCount+=1 end},
 },Client)
 c.visualUpload:Begin('session')
 function c:Paint() table.insert(log,'sample');self.finishPaint=false end
 return c,log
end
table.clear(Net.requests)
local c,log=client()
c:RequestPaintEnd()
check(c.visualClosing and not c.finishPaint,'exit without a gesture creates no final stroke')
check(#Net.requests==0 and #log==0,'exit request preserves camera and awaits synchronization')
c:RequestPaintEnd()
check(not c.finishPaint,'repeated exit request remains idempotent')
local active,activeLog=client()
active.drawing=true
active.touch={}
active.rotationAnchor=R.Vector2.new(1,1)
active:RequestPaintEnd()
check(active.finishPaint and not active.drawing and active.touch==nil,'active exit closes the existing gesture')
check(active.pointer==R.Vector2.new(800,900),'exit button coordinates cannot become the final paint endpoint')
check(active.angularSpeed==0 and active.rotationAnchor==nil,'closing clears pending rotation')
local pointer=active.pointer
active:OnMove({UserInputType=R.Enum.UserInputType.MouseMovement,Position=R.Vector3.new(900,950,0)})
active:OnRelease({UserInputType=R.Enum.UserInputType.MouseButton1,Position=R.Vector3.new(901,951,0)})
active:OnInput({UserInputType=R.Enum.UserInputType.MouseButton1,Position=R.Vector3.new(902,952,0)},false)
active:ResetPaintView()
check(active.pointer==pointer and active.finishPaint and not active.drawing,'move, release and begin cannot change a closing gesture')
check(active.orientation==C.Angles(.3,.2,0) and #Net.requests==0,'reset cannot alter closing pose or emit a new request')
local released=client()
released.drawing=true
released:OnRelease({UserInputType=R.Enum.UserInputType.MouseButton1,Position=R.Vector3.new(101,201,0)})
check(released.finishPaint and not released.drawing and released.pointer==R.Vector2.new(101,201),'normal release saves the idle pointer and closes the held stroke')
released:RequestPaintEnd()
check(released.finishPaint and released.pointer==R.Vector2.new(101,201),'release followed by exit retains the pointer without sampling the button')
-- 调用正式 Update，日志证明采样与栅格化顺序，且等待本地完成后才发结束。
table.clear(Net.requests)
active.orientation=C.identity
active:Update(1/60)
check(activeLog[1]=='sample' and activeLog[2]=='raster' and #activeLog==2,'current-frame sample precedes exactly one raster update')
check(Net.requests[1].action=='EndPaint','ready local raster allows synchronized exit')
active:ExitView()
check(active.paintId==nil and active.session==nil and not active.drawing and not active.finishPaint,'confirmed exit clears paint input state')
check(activeLog[3]=='camera-exit' and active.visualUpload.session==nil,'camera exits only on confirmation and upload owner clears')
local cameraCalls=#activeLog
active:ExitView()
check(#activeLog==cameraCalls,'duplicate exit confirmation cannot restore camera twice')
local waiting=client()
waiting.orientation=C.identity
waiting.view.IsReady=function() return false end
waiting:RequestPaintEnd();table.clear(Net.requests);waiting:Update(1/60)
check(#Net.requests==0 and waiting.paintId=='body','client remains in view until local raster is complete')
waiting.view.IsReady=function() return true end
B.time+=.1;waiting:Update(1/60)
check(Net.requests[1].action=='EndPaint','client automatically finishes after raster catches up')
local respawn=client()
respawn.drawing=true;respawn.finishPaint=true;respawn.touch={}
respawn.rotationAnchor=R.Vector2.new(1,1)
respawn:ExitView()
check(respawn.touch==nil and respawn.brushFrame==nil and respawn.rotationAnchor==nil and #respawn.paintSamples==0 and respawn.angularSpeed==0,'respawn exit releases all gesture ownership')
-- 原会话清理后，新会话仍可正常接受输入。
respawn.paintId='next-body';respawn.session='next-session';respawn.visualGesture=0
respawn:OnInput({UserInputType=R.Enum.UserInputType.MouseButton1,Position=R.Vector3.new(20,30,0)},false)
check(respawn.drawing and respawn.visualGesture==1 and respawn.pointer==R.Vector2.new(20,30),'reentry starts a fresh gesture')

table.clear(Net.requests)
local painter=client()
painter.Paint=nil
painter.orientation=C.identity
painter.angularSpeed=0
local model={}
painter.bodies.GetPaintModel=function() return model end
painter.presentation.center,painter.presentation.model=R.Vector3.zero,model
painter.presentation.geometry,painter.presentation.orientation={radius=3,halfExtents=R.Vector3.new(1.5,1,0.8)},C.identity
-- 模拟 3D 椭圆体投影限制区域：X 半轴 150px，Y 半轴 100px
local ellipsoidRx, ellipsoidRy = 150, 100
B.workspace.CurrentCamera={
	CFrame=C.identity,
	WorldToScreenPoint=function(_,p) return R.Vector3.new(p.X*100,p.Y*100,10) end,
	ViewportSize=R.Vector2.new(1920,1080),
}
B.resolve={
	ellipsoidPoint=function(_orientation,point)
		local nx, ny = point.X / ellipsoidRx, point.Y / ellipsoidRy
		local r = math.sqrt(nx * nx + ny * ny)
		if r <= 1 then
			return point, R.Vector3.new(point.X / 100, point.Y / 100, 0), false
		end
		local clampedTip = R.Vector2.new(point.X / r, point.Y / r)
		return clampedTip, R.Vector3.new(clampedTip.X / 100, clampedTip.Y / 100, 0), true
	end,
	cast=function(orientation,point)
		local axis,angle=orientation:ToAxisAngle()
		local x=point.X-axis.X*angle*30
		if x<-100 or x>200 or math.abs(point.Y)>80 then return nil end
		return {point=point,localPoint=R.Vector3.new(x/300,point.Y/300,0),sample={part='UpperTorso',face=1,u=(x+100)/300,v=.5}}
	end,
}
local drawn={}
painter.view.DrawLocal=function(_,_,_,_,samples) table.insert(drawn,samples) end
-- 默认 PaintRotationEnabled=false 时按下并拖动只落笔手绘，不产生旋转锚点与旋转角速度。
check(Config.Paint.Flip.RotationEnabled == false, 'PaintRotationEnabled defaults to false')
local noRotTouch={UserInputType=R.Enum.UserInputType.Touch,Position=R.Vector3.new(10,0,0)}
painter:OnInput(noRotTouch,false)
check(painter.rotationAnchor == nil, 'disabled PaintRotationEnabled creates no rotation anchor')
noRotTouch.Position=R.Vector3.new(80,0,0)
painter:OnMove(noRotTouch)
painter:StepPaintRotation(.03)
painter:Paint(B.time)
check(painter.orientation == C.identity and painter.angularSpeed == 0 and #drawn > 0,
	'disabled PaintRotationEnabled keeps body flat without rotating while still hand-drawing')
painter:OnRelease(noRotTouch)
table.clear(drawn)
table.clear(painter.paintSamples)
table.clear(Net.requests)
painter.pendingCoverage = nil

Config.Paint.Flip.RotationEnabled = true
local touch={UserInputType=R.Enum.UserInputType.Touch,Position=R.Vector3.new(100,0,0)}
painter:OnInput(touch,false)
painter:OnMove({UserInputType=R.Enum.UserInputType.MouseMovement,Position=R.Vector3.new(900,950,0)})
check(painter.pointer.X==100,'unrelated mouse motion cannot take ownership of a touch gesture')
painter:Paint(B.time)
-- 拖到椭圆体外侧加速旋转：白膜立即旋转，画笔平滑贴合椭圆体投影边缘。
touch.Position=R.Vector3.new(400,0,0)
painter:OnMove(touch)
painter:StepPaintRotation(.03)
painter.presentation.orientation=painter.orientation
local tip=painter:Paint(B.time+.03)
local endpoint=drawn[#drawn][#drawn[#drawn]]
check(painter.orientation~=C.identity and math.abs(tip.X-ellipsoidRx)<1e-4 and math.abs(tip.Y)<1e-4 and endpoint.orientation==painter.orientation,
	'dragging outside ellipsoid clamps brush onto ellipsoid boundary while spinning immediately')
painter:StepPaintRotation(.03)
painter.presentation.orientation=painter.orientation
local tip2=painter:Paint(B.time+.06)
check(tip2==tip and drawn[#drawn][#drawn[#drawn]].u<endpoint.u,'stationary clamped brush paints continuously as body rotates')
local orientation=painter.orientation
local beforeRelease=#drawn
painter:OnRelease(touch)
painter:StepPaintRotation(.03)
check(painter.orientation==orientation and painter.touch==nil and painter.finishPaint,'touch release stops rotation immediately')
local restTip=painter:Paint(B.time+Config.Paint.Network.BatchInterval+.01)
local uploaded={}
local index=1
while painter.pendingCoverage or #painter.paintSamples>0 do
	local sent=Net.requests[index]
	check(sent and sent.action=='Paint' and #sent.samples<=Config.Paint.Network.CoverageBatchSize,'bounded coverage packet')
	for _,sample in sent.samples do table.insert(uploaded,sample) end
	painter:OnNotice({kind='PaintPose',id='body',session='session',sequence=sent.sequence,progress=.1})
	B.time+=.2
	painter:Paint(B.time)
	index+=1
end
local expected={}
for _,batch in drawn do for _,sample in batch do table.insert(expected,sample) end end
check(#uploaded==#expected,'coverage retains every displayed sample')
for i,sample in uploaded do check(sample==expected[i],'packet boundaries preserve paint order') end
check(restTip==nil and #drawn==beforeRelease and not painter.finishPaint,'release waits for all samples to be acknowledged')
painter:ResetPaintView()
check(painter.orientation==C.identity and painter.brushFrame==nil and Net.requests[#Net.requests].action=='ResetView','reset restores neutral and breaks the current stroke')
painter.presentation.orientation=C.identity
local mouse={UserInputType=R.Enum.UserInputType.MouseButton1,Position=R.Vector3.new(230,0,0)}
local move={UserInputType=R.Enum.UserInputType.MouseMovement,Position=mouse.Position}
painter:OnMove(move)
check(painter:Paint(B.time)==R.Vector2.new(230,0),'idle pen follows the raw pointer outside the white body')
local beforeTap=#painter.paintSamples
painter:OnInput(mouse,false)
local clampedFrame=painter.brushFrame
check(clampedFrame~=nil and clampedFrame.clamped and clampedFrame.contact~=nil and #painter.paintSamples==beforeTap+1 and math.abs(clampedFrame.tip.X-ellipsoidRx)<1e-4,
	'pressing outside ellipsoid clamps brush onto ellipsoid boundary and stamps body')
check(painter:Paint(B.time)==clampedFrame.tip,'while drawing, brush cursor displays at the ellipsoid-clamped position')
painter:OnRelease(mouse)
local rested=painter:Paint(B.time)
check(math.abs(rested.X-ellipsoidRx)<1e-4 and math.abs(rested.Y)<1e-4,'released mouse pen stays on the clamped ellipsoid tip')
move.Position=R.Vector3.new(240,0,0)
painter:OnMove(move)
local shifted=painter:Paint(B.time)
check(math.abs(shifted.X-(ellipsoidRx+10))<1e-4 and math.abs(shifted.Y)<1e-4,'mouse motion after release continues from the ellipsoid tip')
mouse.Position=R.Vector3.new(240,0,0)
painter:OnInput(mouse,false)
check(painter.rotationAnchor~=nil and math.abs(painter.rotationAnchor.X-(ellipsoidRx+10))<1e-4 and math.abs(painter.rotationAnchor.Y)<1e-4,'the next press anchors at the rebased tip')
painter:OnRelease(mouse)
painter.pointerOrigin,painter.hardwareOrigin=nil,nil

-- 客户端本地覆盖去重：对真实曲面模型重复发送已涂过的采样点时，不反复堆积 paintSamples 队列。
local Curve=require('./CurvedSurface')
local Data=require('./BodySurfaceData')
local realModel=R.Instance.new('Model')
local realTorso=R.Instance.new('Part')
realTorso.Name,realTorso.Size='UpperTorso',Data.Parts.UpperTorso.size
realTorso:SetAttribute('Paintable',true)
realTorso:SetAttribute('SurfaceVersion',Curve.Version)
realTorso.CFrame=C.identity
realTorso.Parent=realModel
local hitSample=Curve.Intersect(realTorso,R.Vector3.new(0,0,-4),R.Vector3.zAxis,10)
assert(hitSample,'real curved hit fixture')
painter.bodies.GetPaintModel=function() return realModel end
painter.presentation.model=realModel
painter.localCovered={}
painter.localProgress,painter.localArea,painter.localTotalArea=0,0,0
painter.lastSync=B.time
painter.lastHint=B.time
painter.items.body={id='body',model=realModel,progress=0}
local reportedProgress=0
painter.ui.SetProgress=function(_,value) reportedProgress=value end
table.clear(painter.paintSamples)
B.resolve={
	ellipsoidPoint=function(_ori,pt) return pt,R.Vector3.new(0,0,-0.5),false end,
	cast=function(_ori,pt)
		return {point=pt,localPoint=Curve.Point(realTorso,hitSample),sample=table.clone(hitSample)}
	end,
}
painter.orientation,painter.presentation.orientation=C.identity,C.identity
mouse.Position=R.Vector3.new(10,10,0)
painter:OnInput(mouse,false)
local firstQueued=#painter.paintSamples
check(firstQueued==1,'first hit on uncovered cell queues into paintSamples')
check(painter.localProgress>0 and painter.localProgress<=0.99,'client predicts coverage progress immediately on local stroke before server reply')
painter:Update(1/60)
check(reportedProgress==painter.localProgress and painter.items.body.progress==0,'UI displays immediate local progress while server item.progress is still 0')
painter:OnNotice({kind='PaintPose',id='body',session='session',orientation=C.identity,progress=math.min(0.95,painter.localProgress+0.2)})
check(painter.localProgress>=painter.items.body.progress,'server PaintPose monotonically raises local progress without rollback')
painter:OnRelease(mouse)
-- 再次在同一已涂过的位置反复点击 10 次，本地去重直接过滤，不再膨胀上传队列。
for k=1,10 do
	mouse.Position=R.Vector3.new(10+k*0.001,10,0)
	painter:OnInput(mouse,false)
	painter:OnRelease(mouse)
end
check(#painter.paintSamples==firstQueued,'local coverage deduplication prevents duplicate samples from clogging upload queue')
-- 背面旋转切片点不会被客户端提前写入 localCovered，翻到正面后仍可正常上报服务端。
do
	local backHit = Curve.Intersect(realTorso, R.Vector3.new(0, 0, 4), -R.Vector3.zAxis, 10)
	assert(backHit, 'back curved hit fixture')
	local sliceBack = table.clone(backHit)
	sliceBack.slice = true
	sliceBack.orientation = C.identity
	local beforeBackCount = #painter.paintSamples
	B.workspace.CurrentCamera.CFrame = C.lookAt(R.Vector3.new(0, 0, -12), R.Vector3.zero)
	painter.presentation.geometry = { center = R.Vector3.zero, rest = C.identity, radius = 2, halfExtents = R.Vector3.new(1, 1, 1) }
	B.resolve = {
		ellipsoidPoint = function(_ori, pt) return pt, R.Vector3.new(0, 0, -0.5), false end,
		cast = function(_ori, pt)
			return { point = pt, localPoint = Curve.Point(realTorso, sliceBack), sample = table.clone(sliceBack) }
		end,
	}
	mouse.Position = R.Vector3.new(15, 15, 0)
	painter:OnInput(mouse, false)
	painter:OnRelease(mouse)
	check(#painter.paintSamples == beforeBackCount, 'back-hemisphere slice sample is not queued or poisoned into localCovered')
	-- 旋转 180° 将该背面转至面向镜头后，客户端应正常记录并上报。
	local flipped = C.Angles(0, math.pi, 0)
	local frontSlice = table.clone(backHit)
	frontSlice.slice = true
	frontSlice.orientation = flipped
	painter.orientation = flipped
	painter.presentation.orientation = flipped
	realTorso.CFrame = flipped
	B.resolve = {
		ellipsoidPoint = function(_ori, pt) return pt, R.Vector3.new(0, 0, -0.5), false end,
		cast = function(_ori, pt)
			return { point = pt, localPoint = Curve.Point(realTorso, frontSlice), sample = table.clone(frontSlice) }
		end,
	}
	mouse.Position = R.Vector3.new(16, 16, 0)
	painter:OnInput(mouse, false)
	painter:OnRelease(mouse)
	check(#painter.paintSamples == beforeBackCount + 1, 'previously rejected back-hemisphere cell queues normally once rotated to camera side')
	painter.orientation, painter.presentation.orientation = C.identity, C.identity
	B.workspace.CurrentCamera.CFrame = C.identity
end
realModel:Destroy()
painter.bodies.GetPaintModel=function() return model end
painter.presentation.model=model
B.resolve={
	ellipsoidPoint=function(_orientation,point)
		local nx, ny = point.X / ellipsoidRx, point.Y / ellipsoidRy
		local r = math.sqrt(nx * nx + ny * ny)
		if r <= 1 then
			return point, R.Vector3.new(point.X / 100, point.Y / 100, 0), false
		end
		local clampedTip = R.Vector2.new(point.X / r, point.Y / r)
		return clampedTip, R.Vector3.new(clampedTip.X / 100, clampedTip.Y / 100, 0), true
	end,
	cast=function(orientation,point)
		local axis,angle=orientation:ToAxisAngle()
		local x=point.X-axis.X*angle*30
		if x<-100 or x>200 or math.abs(point.Y)>80 then return nil end
		return {point=point,localPoint=R.Vector3.new(x/300,point.Y/300,0),sample={part='UpperTorso',face=1,u=(x+100)/300,v=.5}}
	end,
}
painter.pointerOrigin,painter.hardwareOrigin=nil,nil

-- 按住按下点：白膜停转；按下点画，静止不重复盖墨，死区内移动指针支持手绘。
mouse.Position=R.Vector3.new(0,0,0)
painter:OnInput(mouse,false)
local afterTap=#painter.paintSamples
painter:StepPaintRotation(.05)
painter.presentation.orientation=painter.orientation
painter:Paint(B.time+.05)
check(painter.orientation==C.identity and #painter.paintSamples==afterTap,'holding still at the press point keeps body still with zero duplicate ink')
move.Position=R.Vector3.new(1,0,0)
painter:OnMove(move)
painter:StepPaintRotation(.05)
painter.presentation.orientation=painter.orientation
painter:Paint(B.time+.1)
check(painter.orientation==C.identity and #painter.paintSamples>afterTap,'moving inside the press-point deadzone hand-draws without rotating')
painter:OnRelease(mouse)
check(painter.rotationAnchor==nil,'release clears the press-point rotation anchor')

-- 远离白膜中心按住不动不转；相同拖拽位移给出相同角速度，与离中心远近无关。
painter.pointerOrigin,painter.hardwareOrigin=nil,nil
mouse.Position=R.Vector3.new(400,0,0)
painter.orientation=C.identity
painter:OnInput(mouse,false)
painter:StepPaintRotation(.05)
check(painter.orientation==C.identity and painter.angularSpeed==0,'holding still far from the body center does not rotate')
painter:OnRelease(mouse)
local function dragSpeed(fromX,toX)
	painter.pointerOrigin,painter.hardwareOrigin=nil,nil
	painter.orientation=C.identity
	painter.angularSpeed=0
	mouse.Position=R.Vector3.new(fromX,0,0)
	painter:OnInput(mouse,false)
	move.Position=R.Vector3.new(toX,0,0)
	painter:OnMove(move)
	painter:StepPaintRotation(.05)
	local speed=painter.angularSpeed
	painter:OnRelease(mouse)
	return speed
end
local nearSpeed,farSpeed=dragSpeed(0,200),dragSpeed(300,500)
check(nearSpeed>0 and math.abs(nearSpeed-farSpeed)<1e-6,'equal drag from the press point gives the same angular speed near or far from the body center')
B.workspace.CurrentCamera=nil

local observer=client()
observer.paintId,observer.session=nil,nil
observer.snapshot={tableId='body',session='current'}
observer.items.body={progress=0}
local applied=false
observer.view.Apply=function() applied=true end
observer:OnNotice({kind='PaintPose',id='body',session='current',orientation=C.Angles(-2,1.2,.3),progress=.3})
observer:OnNotice({kind='VisualDelta',id='body',session='current',segments={},orientation=C.identity})
observer:OnNotice({kind='PaintPose',id='body',session='old',orientation=C.identity,progress=.1})
check(applied and observer.presentation.targetOrientation==C.Angles(-2,1.2,.3) and observer.items.body.progress==.3,
	'visual acknowledgement and previous-session pose cannot roll back the observer')
Config.Paint.Flip.RotationEnabled = false
observer:OnNotice({kind='PaintPose',id='body',session='current',orientation=C.Angles(1,1,1),progress=.4})
check(observer.presentation.targetOrientation==C.identity and observer.items.body.progress==.4,
	'disabled PaintRotationEnabled locks observer targetOrientation to identity')

-- 非旋转模式下鼠标松手不重基指针/不调 SnapPointerToBrush，并清空 pointerOrigin/hardwareOrigin 保持 1:1。
do
	B.workspace.CurrentCamera = {
		CFrame = C.identity,
		WorldToScreenPoint = function(_, p) return R.Vector3.new(p.X * 100, p.Y * 100, 10) end,
		ViewportSize = R.Vector2.new(1920, 1080),
	}
	B.resolve = {
		ellipsoidPoint = function(_orientation, point)
			local nx, ny = point.X / ellipsoidRx, point.Y / ellipsoidRy
			local r = math.sqrt(nx * nx + ny * ny)
			if r <= 1 then
				return point, R.Vector3.new(point.X / 100, point.Y / 100, 0), false
			end
			local clampedTip = R.Vector2.new(point.X / r, point.Y / r)
			return clampedTip, R.Vector3.new(clampedTip.X / 100, clampedTip.Y / 100, 0), true
		end,
		cast = function(_orientation, point)
			return { point = point, localPoint = R.Vector3.new(point.X / 300, point.Y / 300, 0), sample = { part = 'UpperTorso', face = 1, u = 0.5, v = 0.5 } }
		end,
	}
	local flatMouse = client()
	flatMouse.Paint = nil
	flatMouse.orientation = C.identity
	flatMouse.bodies.GetPaintModel = function() return model end
	flatMouse.presentation.model = model
	flatMouse.presentation.geometry = { radius = 3, halfExtents = R.Vector3.new(1.5, 1, 0.8) }
	flatMouse.presentation.orientation = C.identity
	local pressMouse = { UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(230, 0, 0) }
	local moveMouse = { UserInputType = R.Enum.UserInputType.MouseMovement, Position = R.Vector3.new(235, 0, 0) }
	flatMouse:OnInput(pressMouse, false)
	flatMouse:OnMove(moveMouse)
	flatMouse:OnRelease({ UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(235, 0, 0) })
	check(flatMouse.pointer == R.Vector2.new(235, 0) and flatMouse.pointerOrigin == nil and flatMouse.hardwareOrigin == nil,
		'non-rotation mouse release keeps raw pointer without SnapPointerToBrush rebase')
	moveMouse.Position = R.Vector3.new(250, 0, 0)
	flatMouse:OnMove(moveMouse)
	check(flatMouse.pointer == R.Vector2.new(250, 0), 'mouse motion after non-rotation release stays 1:1 with system pointer')

	-- 即使存在残留偏移/钳制帧，关闭旋转松手时也会直接清零而不重基到笔尖。
	flatMouse.drawing = true
	flatMouse.pointerOrigin = R.Vector2.new(10, 10)
	flatMouse.hardwareOrigin = R.Vector2.new(50, 50)
	flatMouse.brushFrame = {
		orientation = C.identity,
		pointer = R.Vector2.new(230, 0),
		tip = R.Vector2.new(ellipsoidRx, 0),
		clamped = true,
	}
	flatMouse:OnRelease({ UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(230, 0, 0) })
	check(flatMouse.pointerOrigin == nil and flatMouse.hardwareOrigin == nil and flatMouse.pointer ~= R.Vector2.new(ellipsoidRx, 0),
		'non-rotation release clears stale pointer origins instead of snapping to clamped brush tip')
	B.workspace.CurrentCamera = nil
end

-- 非旋转模式覆盖目标采用 PaintFlatTarget，且近距离跳过重叠点不冗余插入 breakBefore 锚点。
do
	local flatCov = client()
	flatCov.Paint = nil
	flatCov.orientation = C.identity
	flatCov.presentation.orientation = C.identity
	local flatTorso = R.Instance.new('Part')
	flatTorso.Name, flatTorso.Size = 'UpperTorso', R.Vector3.new(2, 2, 1)
	flatTorso:SetAttribute('Paintable', true)
	flatTorso.CFrame = C.identity
	local flatModel = R.Instance.new('Model')
	flatTorso.Parent = flatModel
	flatCov.bodies.GetPaintModel = function() return flatModel end
	flatCov.presentation.model = flatModel
	flatCov.presentation.geometry = { radius = 3, halfExtents = R.Vector3.new(1, 1, 0.5) }
	flatCov.items.body = { id = 'body', model = flatModel, progress = 0 }
	B.workspace.CurrentCamera = {
		CFrame = C.identity,
		WorldToScreenPoint = function(_, p) return R.Vector3.new(p.X * 100, p.Y * 100, 10) end,
		ViewportSize = R.Vector2.new(1920, 1080),
	}
	local seqSamples = {
		{ point = R.Vector2.new(0, 0), localPoint = R.Vector3.new(-0.5, 0, -0.5), sample = { part = 'UpperTorso', face = 1, u = 0.25, v = 0.5 } },
		{ point = R.Vector2.new(10, 0), localPoint = R.Vector3.new(-0.499, 0, -0.5), sample = { part = 'UpperTorso', face = 1, u = 0.2505, v = 0.5 } },
		{ point = R.Vector2.new(20, 0), localPoint = R.Vector3.new(-0.44, 0, -0.5), sample = { part = 'UpperTorso', face = 1, u = 0.28, v = 0.5 } },
	}
	local idx = 0
	B.resolve = {
		cast = function()
			idx += 1
			local item = seqSamples[math.min(idx, #seqSamples)]
			return { point = item.point, localPoint = item.localPoint, sample = table.clone(item.sample) }
		end,
	}
	Config.Paint.Flip.RotationEnabled = false
	flatCov.drawing = true
	flatCov.pointer = R.Vector2.new(0, 0)
	flatCov:SamplePaint(B.time)
	flatCov.pointer = R.Vector2.new(4, 0)
	flatCov:SamplePaint(B.time)
	-- 第 1 笔在 u=0.25 落墨，第 2 笔 u=0.2505 无新增面积，第 3 笔 u=0.28（距离 0.059 studs < BrushRadius*1.25）；非旋转不插入 anchor。
	check(#flatCov.paintSamples == 2 and not flatCov.paintSamples[2].breakBefore,
		'non-rotation FilterNewCoverageSamples skips redundant breakBefore anchor within 1.25*BrushRadius')

	-- 对比开启旋转时相同短距跳转仍插入 breakBefore 锚点。
	local rotCov = client()
	rotCov.Paint = nil
	rotCov.orientation = C.identity
	rotCov.presentation.orientation = C.identity
	rotCov.bodies.GetPaintModel = function() return flatModel end
	rotCov.presentation.model = flatModel
	rotCov.presentation.geometry = { radius = 3, halfExtents = R.Vector3.new(1, 1, 0.5) }
	rotCov.items.body = { id = 'body', model = flatModel, progress = 0 }
	idx = 0
	Config.Paint.Flip.RotationEnabled = true
	rotCov.drawing = true
	rotCov.pointer = R.Vector2.new(0, 0)
	rotCov:SamplePaint(B.time)
	rotCov.pointer = R.Vector2.new(4, 0)
	rotCov:SamplePaint(B.time)
	check(#rotCov.paintSamples == 3 and rotCov.paintSamples[2].breakBefore == true,
		'rotation mode preserves breakBefore anchor clone before new sample')

	-- ActivePaintTarget 在非旋转下按 PaintFlatTarget 同步 PaintPose 面积。
	Config.Paint.Flip.RotationEnabled = false
	flatCov.localTotalArea = 100
	flatCov.localArea = 0
	flatCov.localProgress = 0
	flatCov:OnNotice({ kind = 'PaintPose', id = 'body', session = 'session', progress = 0.5 })
	local expectedTarget = (Config :: any).Paint.Brush.FlatTarget or Config.Paint.Brush.Target
	check(math.abs(flatCov.localArea - 100 * expectedTarget * 0.5) < 1e-6,
		'ActivePaintTarget updates flat fallback localArea from server progress')
	B.workspace.CurrentCamera = nil
	flatModel:Destroy()
end

-- 曲面图腾客户端预测与静默防误触：图腾区内点击推进 localTotemCoveredCount 并点亮笔尖光晕；图腾外返回 0 时不触发笔尖光晕或声音。
do
	local Curve = require('./CurvedSurface')
	local Data = require('./BodySurfaceData')
	local MaskData = require('./RuneTotemMaskData')
	local totemModel = R.Instance.new('Model')
	totemModel:SetAttribute('SurfaceVersion', Curve.Version)
	local torso = R.Instance.new('Part')
	torso.Name, torso.Size = 'UpperTorso', Data.Parts.UpperTorso.size
	torso:SetAttribute('Paintable', true)
	torso:SetAttribute('SurfaceVersion', Curve.Version)
	torso:SetAttribute('RestPose', C.Angles(0, math.pi, 0))
	torso.CFrame = C.identity
	torso.Parent = totemModel
	local foot = R.Instance.new('Part')
	foot.Name, foot.Size = 'LeftFoot', Data.Parts.LeftFoot.size
	foot:SetAttribute('Paintable', true)
	foot:SetAttribute('SurfaceVersion', Curve.Version)
	foot.CFrame = C.identity
	foot.Parent = totemModel

	local mask = MaskData.Get(Config.Paint.Rune.Totems.defaultId)
	local ox, oy = Data.Parts.UpperTorso.restOffset.X, Data.Parts.UpperTorso.restOffset.Y
	local validX, validY = 0, 0
	local foundValid = false
	for gy = 0, mask.gridSize - 1 do
		for gx = 0, mask.gridSize - 1 do
			if MaskData.IsValidCell(mask, gx, gy) then
				local rx = mask.minX + (gx + 0.5) / mask.gridSize * (mask.maxX - mask.minX)
				local ry = mask.maxY - (gy + 0.5) / mask.gridSize * (mask.maxY - mask.minY)
				if math.abs(rx - ox) <= torso.Size.X * 0.30 and math.abs(ry - oy) <= torso.Size.Y * 0.30 then
					validX, validY = rx, ry
					foundValid = true
					break
				end
			end
		end
		if foundValid then break end
	end
	assert(foundValid, 'lifecycle fixture must find valid UpperTorso totem cell')
	local inHit = Curve.Intersect(torso, R.Vector3.new(validX - ox, validY - oy, 4), -R.Vector3.zAxis, 10)
	local outHit
	for _, tri in Curve.Geometry(foot).triangles do
		if not tri.allowed or tri.normal.Z < 0.4 then continue end
		local sample = Curve.ProjectLocal(foot, (tri.a + tri.b + tri.c) / 3)
		local rest = Curve.ToModelRest(foot.Name, Curve.Point(foot, sample))
		if not MaskData.HasAnyValidCell(mask, rest.X, rest.Y, Config.Paint.Brush.Radius) then
			outHit = sample
			break
		end
	end
	assert(outHit, 'foot fixture needs a point outside the actual rune footprint')

	local tc = client()
	tc.Paint = nil
	tc.orientation = C.identity
	tc.presentation.orientation = C.identity
	tc.bodies.GetPaintModel = function() return totemModel end
	tc.presentation.model = totemModel
	tc.presentation.geometry = { radius = 2, halfExtents = R.Vector3.new(1, 1, 0.5) }
	tc.items.body = { id = 'body', model = totemModel, progress = 0, totemId = Config.Paint.Rune.Totems.defaultId }
	tc.paintTotemId = Config.Paint.Rune.Totems.defaultId
	B.workspace.CurrentCamera = {
		CFrame = C.identity,
		WorldToScreenPoint = function(_, p) return R.Vector3.new(p.X * 100, p.Y * 100, 10) end,
		ViewportSize = R.Vector2.new(1920, 1080),
	}
	tc.drawing = true
	-- 图腾外点击：DrawLocal 返回 0，ui.glows 保持 0，localTotemCoveredCount 保持 0
	tc.view.drawReturn = 0
	tc.pointer = R.Vector2.new(10, 10)
	B.resolve = {
		cast = function()
			return { point = R.Vector2.new(10, 10), localPoint = Curve.Point(foot, outHit), sample = table.clone(outHit) }
		end,
	}
	tc:SamplePaint(B.time)
	check(tc.localTotemCoveredCount == 0 and tc.ui.glows == 0,
		'outside-totem stroke keeps localTotemCoveredCount=0 and stays silent without brush glow')

	-- 图腾内有效命中：DrawLocal 返回 >0，触发 BrushGlow，并推进 localTotemCoveredCount
	tc.view.drawReturn = 12
	tc.pointer = R.Vector2.new(20, 20)
	B.resolve = {
		cast = function()
			return { point = R.Vector2.new(20, 20), localPoint = Curve.Point(torso, inHit), sample = table.clone(inHit) }
		end,
	}
	local totem = require('./RuneTotemConfig').Get(tc.paintTotemId)
	local previousThreshold = totem.completeThreshold
	totem.completeThreshold = 0.50
	tc:SamplePaint(B.time)
	local expectedProgress = math.min(0.99, tc.localTotemCoveredCount / math.ceil(mask.totalCells * 0.50))
	check(math.abs(tc.localProgress - expectedProgress) < 1e-6, 'client prediction uses the selected totem threshold')
	totem.completeThreshold = previousThreshold
	check(tc.localTotemCoveredCount > 0 and tc.localProgress > 0 and tc.ui.glows == 1 and not tc.paintFlipped,
		'inside-totem stroke advances bitmap count/progress, triggers brush glow, and never flips')

	local effects = require('./RuneTotemConfig').Get(tc.paintTotemId).effects
	local originalSound = effects.strokeSound
	effects.strokeSound = { enabled = false, name = 'PaintStroke' }
	effects.strokeFlash.enabled = false
	tc.brushFrame = nil
	local playedBefore = #B.playedSounds
	tc:SamplePaint(B.time + 1)
	check(tc.ui.glows == 1 and #B.playedSounds == playedBefore,
		'disabled stroke effects mute the local brush glow and sound on a successful hit')

	effects.strokeSound = { enabled = true, name = 'PaintComplete' }
	tc.brushFrame = nil
	tc:SamplePaint(B.time + 2)
	check(tc.ui.glows == 1 and B.playedSounds[playedBefore + 1] == 'PaintComplete',
		'custom stroke sound plays independently of the stroke glow')
	effects.strokeSound = originalSound
	effects.strokeFlash.enabled = true
	B.workspace.CurrentCamera = nil
	totemModel:Destroy()
end

-- UpdateAltar 在 tossing 分支中不抹除活跃的 completeFlash 高光，过期后由 Update 清理。
do
	local flashClient, flashLog = client()
	table.clear(Net.requests)
	table.clear(B.playedSounds)
	flashClient:OnNotice({ kind = 'FinishPaint', session = 'session', id = 'body' })
	check(#B.playedSounds == 1 and B.playedSounds[1] == 'PaintComplete',
		'FinishPaint plays the completion sound with the ritual')
	check(flashClient.completeFlash ~= nil and flashClient.completeFlash.id == 'body' and flashClient.view.sacrifices.body ~= nil,
		'FinishPaint starts completeFlash sacrifice highlight')
	check(flashClient.view.activated.body == true and flashClient.view.bursts == 1 and flashClient.presentation.tremorCalls == 1,
		'FinishPaint triggers ActivateAll, chest burst, and body tremor completion ritual')
	check(flashClient.completeRitualEnds ~= nil and flashClient.completeRitualEnds > B.time,
		'FinishPaint sets completeRitualEnds dwell window')
	flashClient:Update(1 / 60)
	local sentEndBeforeRitual = false
	for _, r in Net.requests do
		if r.action == 'EndPaint' then sentEndBeforeRitual = true end
	end
	check(not sentEndBeforeRitual, 'EndPaint is held during completion tremor ritual')
	flashClient.items.body = { id = 'body', kind = 'Body', location = 'Altar', flyEnds = B.time + 1 }
	flashClient.items.other = { id = 'other', kind = 'Body', location = 'Altar', flyEnds = B.time + 1 }
	flashClient.bodies.GetAltarModel = function() return {} end
	flashClient.bodies.IsAltarTossing = function() return true end
	flashClient.bodies.Fly = function() end
	flashClient.snapshot = { pool = 0, shelf = 0, items = {}, altarEnds = 0, stationVersions = {} }
	flashClient:UpdateAltar(B.time + 0.05)
	check(flashClient.view.sacrifices.body ~= nil and table.find(flashLog, 'clear-sacrifice:body') == nil,
		'UpdateAltar preserves active completeFlash during altar toss')
	check(table.find(flashLog, 'clear-sacrifice:other') ~= nil,
		'UpdateAltar still clears sacrifice on tossing items without active completeFlash')
	B.time += flashClient.completeFlash.duration + Config.Paint.Rune.CompleteTremorSeconds + 0.05
	flashClient:Update(1 / 60)
	local sentEndAfterRitual = false
	for _, r in Net.requests do
		if r.action == 'EndPaint' then sentEndAfterRitual = r.continuePaint == true end
	end
	check(sentEndAfterRitual, 'EndPaint requests continuation once the completion ritual dwell window expires')
	check(flashClient.completeFlash == nil and flashClient.view.sacrifices.body == nil and table.find(flashLog, 'clear-sacrifice:body') ~= nil,
		'Update clears completeFlash sacrifice after the configured duration')
	local shownNotice
	flashClient.ui.ShowNotice = function(_, notice) shownNotice = notice end
	flashClient:OnNotice({ kind = 'Message', textId = 'RuneComplete' })
	check(shownNotice and shownNotice.textId == 'RuneComplete', 'RuneComplete still shows the completion message')
	check(#B.playedSounds == 1, 'RuneComplete message does not replay the completion sound')
	flashClient:OnNotice({ kind = 'Message', textId = 'FacilityUnlocked' })
	check(#B.playedSounds == 2 and B.playedSounds[2] == 'PaintComplete',
		'FacilityUnlocked still plays its success sound')
end

-- 每套图腾独立控制完成闪烁和音效，补全与完成演出仍执行。
do
	local Totems = require('./RuneTotemConfig')
	local effects = Totems.Get('WatcherMark').effects
	local previousFlash, previousSound = effects.completionFlash, effects.completionSound
	effects.completionFlash = { enabled = false, intensity = 1, seconds = 0.35 }
	effects.completionSound = { enabled = false, name = 'PaintComplete' }

	local quiet = client()
	quiet.paintTotemId = 'WatcherMark'
	table.clear(B.playedSounds)
	quiet:OnNotice({ kind = 'FinishPaint', session = 'session', id = 'body' })
	check(quiet.view.activated.body == false and quiet.completeFlash == nil and #B.playedSounds == 0,
		'disabled per-totem flash and sound are silent while remaining pixels activate')
	check(quiet.view.bursts == 1 and quiet.presentation.tremorCalls == 1,
		'disabling completion flash leaves chest burst and body tremor in place')

	effects.completionFlash = { enabled = true, intensity = 0.4, seconds = 0.8 }
	effects.completionSound = { enabled = true, name = 'PaintStroke' }
	local custom = client()
	custom.paintTotemId = 'WatcherMark'
	custom:OnNotice({ kind = 'FinishPaint', session = 'session', id = 'body' })
	check(custom.completeFlash and custom.completeFlash.intensity == 0.4 and custom.completeFlash.duration == 0.8,
		'completion uses the assigned totem flash duration and strength')
	check(B.playedSounds[1] == 'PaintStroke', 'completion uses the assigned totem sound template')
	effects.completionFlash, effects.completionSound = previousFlash, previousSound
end

-- 自动换批留在画符镜头中，飞行时忽略落笔，新的批次使用独立的覆盖率与上传序号。
do
	local continuing, continuingLog = client()
	continuing.CancelHitFeedback = function() end
	continuing.paintSequence = 9
	continuing.visualUpload.sequence = 4
	continuing.visualClosing = true
	continuing.paintSamples = {{}}
	B.workspace.CurrentCamera = {}
	local arrival = B.time + 0.8
	continuing.brush3D = { SetTemplateName = function() end, SetScaleMultiplier = function() end, SetStyle = function(brush, style) brush.style = style end }
	continuing:OnNotice({kind = 'BeginPaint', id = 'next', session = 'next-session', readyAt = arrival, paintBatch = {'follower'}, totemId = 'BloodOath'})
	local selected = require('./RuneTotemConfig').Get('BloodOath')
	check(continuing.brush3D.style ~= nil and continuing.brush3D.style == selected.brush,
		'continuation binds the brush style for the newly assigned totem')
	check(continuing.paintId == 'next' and continuing.session == 'next-session' and continuing.paintReadyAt == arrival
		and continuing.paintBatch[1] == 'follower' and not table.find(continuingLog, 'camera-exit'),
		'continuation switches batches without leaving the paint camera')
	check(continuing.paintSequence == 0 and continuing.visualUpload.sequence == 0 and #continuing.paintSamples == 0
		and not continuing.visualClosing, 'the new batch starts with fresh local gesture and upload state')
	local touch = {UserInputType = R.Enum.UserInputType.Touch, Position = R.Vector3.zero}
	continuing:OnInput(touch, false)
	check(not continuing.drawing, 'touch input during the incoming flight is ignored')
	local priorTime = B.time
	B.time = arrival
	continuing:OnInput(touch, false)
	check(continuing.drawing and continuing.touch == touch, 'touch input is accepted when the next batch reaches the table')
	B.time = priorTime
	B.workspace.CurrentCamera = nil
end

-- 旁观者以服务端的图腾 ID 为准，先应用配色再播放落笔反馈。
do
	local observer = client()
	local styleApplied
	observer.remoteBrush3D = {
		SetTemplateName = function() end, SetScaleMultiplier = function() end,
		SetStyle = function(_, style) styleApplied = style end,
		SetRemoteState = function(_, _, _, _, visible, glow)
			check(visible and glow and styleApplied ~= nil and styleApplied == require('./RuneTotemConfig').Get('LunarEclipse').brush,
				'observer applies the notice totem style before rendering its pulse')
		end,
	}
	observer:OnNotice({ kind = 'PaintBrush', actor = 2, id = 'streaming-body',
		totemId = 'LunarEclipse', brushVisible = true, brushGlow = true })
end

-- 绘画提示随旋转开关切换 PaintingFlat / Painting；带跟随退出先清 PaintHintText 且延后恢复玩家显隐。
do
	local hintClient = client()
	Config.Paint.Flip.RotationEnabled = false
	hintClient.lastHint = 0
	hintClient:Update(1 / 60)
	check(hintClient.textLog.PaintHintText ~= nil and hintClient.textLog.PaintHintText.textId == 'PaintingFlat',
		'non-rotation paint hint uses PaintingFlat')
	Config.Paint.Flip.RotationEnabled = true
	hintClient.lastHint = 0
	hintClient:Update(1 / 60)
	check(hintClient.textLog.PaintHintText ~= nil and hintClient.textLog.PaintHintText.textId == 'Painting',
		'rotation paint hint uses Painting')
	Config.Paint.Flip.RotationEnabled = false

	local charModel = R.Instance.new('Model')
	local hrp = R.Instance.new('Part')
	hrp.Name = 'HumanoidRootPart'
	hrp.Position = R.Vector3.zero
	hrp.Parent = charModel
	B.player.Character = charModel

	local followClient = client()
	local hiddenPart = R.Instance.new('Part')
	hiddenPart.LocalTransparencyModifier = 1
	followClient.hiddenPlayerParts = { [hiddenPart] = true }
	followClient.textLog.PaintHintText = { textId = 'PaintingFlat' }
	followClient.lastHint = B.time
	followClient:ExitView(B.time)
	check(followClient.paintId == nil and followClient.paintCamera.follow ~= nil,
		'ExitView with altarTossStarted enters camera toss follow')
	check(followClient.textLog.PaintHintText == nil and followClient.lastHint == 0,
		'ExitView clears PaintHintText immediately and resets lastHint')
	check(hiddenPart.LocalTransparencyModifier == 1 and next(followClient.hiddenPlayerParts) ~= nil,
		'ExitView with active camera follow defers restoring hidden players')

	followClient.snapshot = { pool = 0, shelf = 0, items = {}, altarEnds = 0, stationVersions = {} }
	followClient:Update(1 / 60)
	check(hiddenPart.LocalTransparencyModifier == 1 and next(followClient.hiddenPlayerParts) ~= nil,
		'Update keeps players hidden while paintCamera.follow is active')
	check(followClient.textLog.PaintHintText == nil,
		'Update skips regular PaintHintText refresh while paintCamera.follow is active')

	followClient.paintCamera.follow = nil
	B.time += 0.2
	followClient:Update(1 / 60)
	check(hiddenPart.LocalTransparencyModifier == 0 and next(followClient.hiddenPlayerParts) == nil,
		'Update restores hidden players immediately after paintCamera.follow ends')
	check(followClient.textLog.HintText == nil,
		'Update no longer writes legacy bottom HintText after paintCamera.follow ends')

	local plainExit = client()
	local hiddenPart2 = R.Instance.new('Part')
	hiddenPart2.LocalTransparencyModifier = 1
	plainExit.hiddenPlayerParts = { [hiddenPart2] = true }
	plainExit.textLog.PaintHintText = { textId = 'PaintingFlat' }
	plainExit:ExitView()
	check(plainExit.paintCamera.follow == nil and hiddenPart2.LocalTransparencyModifier == 0 and next(plainExit.hiddenPlayerParts) == nil,
		'ExitView without camera follow restores hidden players immediately')
	check(plainExit.textLog.PaintHintText == nil and plainExit.lastHint == 0,
		'ExitView without camera follow also clears PaintHintText and resets lastHint')

	B.player.Character = nil
	charModel:Destroy()
end

-- 落笔绘画限速与平滑追随：仅接触/途经未绘制符文时限速，已画区与空白区按自由速率平滑追随，松手不拉瞬移线且悬停回到真实光标。
do
	local MaskData = require('./RuneTotemMaskData')
	local mask = MaskData.Get('DemonCrest')
	local firstIdx = mask.partCells[1].cells[1]
	local gx = firstIdx % mask.gridSize
	local gy = math.floor(firstIdx / mask.gridSize)
	local cx = mask.minX + ((gx + 0.5) / mask.gridSize) * (mask.maxX - mask.minX)
	local cy = mask.maxY - ((gy + 0.5) / mask.gridSize) * (mask.maxY - mask.minY)
	local maskCovered = {}
	check(MaskData.HasAnyUncoveredCell(mask, cx, cy, 0.18, maskCovered),
		'HasAnyUncoveredCell detects valid rune cells before painting')
	MaskData.StampCircle(mask, cx, cy, 0.18, maskCovered)
	check(not MaskData.HasAnyUncoveredCell(mask, cx, cy, 0.05, maskCovered),
		'HasAnyUncoveredCell returns false once rune cells are covered')
	check(not MaskData.HasAnyUncoveredCell(mask, 100, 100, 0.18, nil),
		'HasAnyUncoveredCell returns false outside valid rune mask area')

	local PaintBrush = require('./PaintBrushContact')
	local savedMaxSpeed = Config.Paint.Brush.DrawMaxSpeedPixels
	local savedResponse = Config.Paint.Brush.DrawFollowResponse
	local savedFreeResponse = Config.Paint.Brush.DrawFreeFollowResponse
	Config.Paint.Brush.DrawMaxSpeedPixels = 550
	Config.Paint.Brush.DrawFollowResponse = 18
	Config.Paint.Brush.DrawFreeFollowResponse = 28

	local origin = R.Vector2.new(0, 0)
	local farTarget = R.Vector2.new(1000, 0)
	local dt = 0.05
	local hdViewport = R.Vector2.new(1920, 1080)
	local halfViewport = R.Vector2.new(1080, 540)

	local stay = PaintBrush.StepPointer(origin, farTarget, 0, hdViewport)
	check(stay == origin, 'StepPointer keeps current position when dt <= 0')

	local hdStep = PaintBrush.StepPointer(origin, farTarget, dt, hdViewport)
	local expectedHd = 550 * dt
	check(hdStep.X > 0 and math.abs(hdStep.X - expectedHd) < 1e-3 and hdStep.Y == 0,
		'StepPointer caps 1080p drag speed to PaintDrawMaxSpeedPixels * dt')

	local halfStep = PaintBrush.StepPointer(origin, farTarget, dt, halfViewport)
	local expectedHalf = 550 * 0.5 * dt
	check(halfStep.X > 0 and math.abs(halfStep.X - expectedHalf) < 1e-3,
		'StepPointer scales max speed proportionally to viewport short side')

	local freeStep = PaintBrush.StepPointer(origin, farTarget, dt, hdViewport, function() return false end)
	local expectedFree = 1000 * (1 - math.exp(-28 * dt))
	check(freeStep.X > expectedHd * 10 and math.abs(freeStep.X - expectedFree) < 1e-3,
		'StepPointer moves at free follow rate without speed cap in already-painted or blank areas')

	local entryStep = PaintBrush.StepPointer(origin, farTarget, dt, hdViewport, function(p) return p.X >= 100 end)
	check(entryStep.X >= 50 and entryStep.X <= 100 + expectedHd + 1e-3,
		'StepPointer brakes immediately when path enters uncovered rune cells instead of overshooting')

	local slowProbeStep = PaintBrush.StepPointer(origin, farTarget, dt, hdViewport, function() return true end)
	check(math.abs(slowProbeStep.X - expectedHd) < 1e-3,
		'StepPointer applies slow speed cap immediately when starting on uncovered rune cells')

	Config.Paint.Brush.DrawMaxSpeedPixels = 0
	local uncapped = PaintBrush.StepPointer(origin, farTarget, dt, hdViewport)
	check(uncapped == farTarget, 'StepPointer returns target directly when PaintDrawMaxSpeedPixels <= 0')

	Config.Paint.Brush.DrawMaxSpeedPixels = savedMaxSpeed
	Config.Paint.Brush.DrawFollowResponse = savedResponse
	Config.Paint.Brush.DrawFreeFollowResponse = savedFreeResponse

	Config.Paint.Flip.RotationEnabled = false
	local slowClient = client()
	slowClient.Paint = nil
	slowClient.orientation = C.identity
	local slowModel = {}
	slowClient.bodies.GetPaintModel = function() return slowModel end
	slowClient.presentation.center, slowClient.presentation.model = R.Vector3.zero, slowModel
	slowClient.presentation.geometry, slowClient.presentation.orientation = { radius = 3, halfExtents = R.Vector3.new(1.5, 1, 0.8) }, C.identity
	B.workspace.CurrentCamera = {
		CFrame = C.identity,
		WorldToScreenPoint = function(_, p) return R.Vector3.new(p.X * 100, p.Y * 100, 10) end,
		ViewportSize = R.Vector2.new(1920, 1080),
	}
	B.resolve = {
		cast = function(_, point)
			if point.X < -100 or point.X > 200 or math.abs(point.Y) > 80 then return nil end
			return { point = point, localPoint = R.Vector3.new(point.X / 300, point.Y / 300, 0), sample = { part = 'UpperTorso', face = 1, u = (point.X + 100) / 300, v = 0.5 } }
		end,
	}
	local slowDrawn = {}
	slowClient.view.DrawLocal = function(_, _, _, _, samples)
		for _, s in samples do
			table.insert(slowDrawn, s)
		end
	end

	-- 空白区（白膜外）不限速，按自由追随快速逼近光标。
	slowClient:OnInput({ UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(-500, 0, 0) }, false)
	slowClient:OnMove({ UserInputType = R.Enum.UserInputType.MouseMovement, Position = R.Vector3.new(-200, 0, 0) })
	B.time += 0.05
	local blankTip = slowClient:Paint(B.time, 0.05)
	check(blankTip ~= nil and (blankTip.X - (-500)) > Config.Paint.Brush.DrawMaxSpeedPixels * 0.05 * 2,
		'Paint does not cap brush speed while moving in blank area outside body')
	slowClient:OnRelease({ UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(-200, 0, 0) })

	-- 在未绘制区域落笔移动时触发限速，且松手不会把墨迹瞬移到远端光标。
	slowClient:OnInput({ UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(0, 0, 0) }, false)
	check(slowClient.drawPointer == R.Vector2.new(0, 0), 'OnInput initializes drawPointer at the press coordinate')

	slowClient:OnMove({ UserInputType = R.Enum.UserInputType.MouseMovement, Position = R.Vector3.new(400, 0, 0) })
	check(slowClient.pointer == R.Vector2.new(400, 0), 'OnMove keeps real pointer at hardware cursor')

	B.time += 0.05
	local laggedTip = slowClient:Paint(B.time, 0.05)
	local maxAllowedStep = Config.Paint.Brush.DrawMaxSpeedPixels * 0.05 + 1e-3
	check(laggedTip ~= nil and laggedTip.X > 0 and laggedTip.X <= maxAllowedStep and laggedTip.X < 400,
		'Paint limits brush tip travel speed below raw cursor jump on uncovered area')
	check(slowClient.drawPointer ~= nil and slowClient.drawPointer.X <= maxAllowedStep,
		'drawPointer remains speed-capped while real pointer stays ahead')

	local maxDrawnU = 0
	for _, s in slowDrawn do
		if s.u > maxDrawnU then maxDrawnU = s.u end
	end
	check(maxDrawnU <= (100 + maxAllowedStep) / 300 + 1e-4,
		'drawn ink samples stay within speed-capped brush position')

	local drawnCountBeforeRelease = #slowDrawn
	slowClient:OnRelease({ UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.new(400, 0, 0) })
	check(not slowClient.drawing and slowClient.drawPointer == nil and slowClient.lastDrawStepAt == nil,
		'OnRelease stops drawing and clears drawPointer state')
	check(slowClient.pointer == R.Vector2.new(400, 0),
		'OnRelease keeps real pointer at release coordinate for hover')
	local maxDrawnUAfterRelease = 0
	for _, s in slowDrawn do
		if s.u > maxDrawnUAfterRelease then maxDrawnUAfterRelease = s.u end
	end
	check(#slowDrawn == drawnCountBeforeRelease and maxDrawnUAfterRelease <= (100 + maxAllowedStep) / 300 + 1e-4,
		'OnRelease does not teleport ink stroke to the distant cursor')

	B.workspace.CurrentCamera = nil
end

-- 客户端提示降级与延续清理：即使 curvedView:SetAssistPart 返回 false，3D 信标、HintText 与一笔收尾索引仍应生效；continuing 入台时清理旧提示。
do
	local Curve = require('./CurvedSurface')
	local Data = require('./BodySurfaceData')
	local assistClient = client()
	assistClient.Paint = function() return assistClient.pointer end
	assistClient.Carried = function() return {} end
	assistClient.Held = function() return nil end
	assistClient.ShoulderOccupied = function() return false end
	assistClient.CancelHitFeedback = function() end
	assistClient.ui.CanShowPaintAssist = function() return true end

	local assistCalls = {}
	local setPartFalse = true
	assistClient.view.SetAssistEffect = function(_, part, localPos, color)
		table.insert(assistCalls, { part = part, localPos = localPos, color = color })
	end
	assistClient.view.curved = {
		SetAssistPart = function()
			return not setPartFalse
		end,
		GetAssistColor = function()
			return R.Color3.fromRGB(255, 196, 24)
		end,
	}

	local curvedModel = R.Instance.new('Model')
	curvedModel:SetAttribute('SurfaceVersion', Curve.Version)
	local torso = R.Instance.new('Part')
	torso.Name, torso.Size, torso.CFrame = 'UpperTorso', Data.Parts.UpperTorso.size, C.identity
	torso:SetAttribute('SurfaceVersion', Curve.Version)
	torso:SetAttribute('Paintable', true)
	torso.Parent = curvedModel
	assistClient.bodies.GetPaintModel = function() return curvedModel end

	local validSample = Curve.Intersect(torso, R.Vector3.new(0, 0, 5), -R.Vector3.zAxis, 10)
	assert(validSample, 'curved assist fixture must hit UpperTorso')

	B.workspace.CurrentCamera = {
		CFrame = C.new(0, 0, 10),
		WorldToScreenPoint = function(_, p) return R.Vector3.new(p.X * 100 + 500, p.Y * 100 + 500, 10), true end,
		ViewportSize = R.Vector2.new(1920, 1080),
	}

	assistClient.paintAssist = { samples = { validSample }, sweep = true, coveredCount = 500 }
	assistClient.paintAssistChangedAt = B.time
	B.time += 0.2
	assistClient:Update(1 / 60)

	check(assistClient.paintAssistVisible == true,
		'Client:Update keeps paintAssistVisible true even when curvedView:SetAssistPart returns false')
	check(#assistCalls == 1 and assistCalls[1].part == torso and assistCalls[1].localPos ~= nil,
		'Client:Update activates 3D assist beacon even when curvedView:SetAssistPart returns false')
	check(assistClient.textLog.PaintHintText and assistClient.textLog.PaintHintText.textId == 'PaintAssistSweep',
		'Client:Update displays PaintAssistSweep hint text for sweep assist')
	check(assistClient.paintAssistIndex == 1 and assistClient.paintAssistCoverage == 500,
		'Client:Update populates paintAssistIndex and paintAssistCoverage for sweep completion')

	-- continuing EnterView 清理旧会话残留的提示状态
	assistClient:EnterView('next-body', 'next-session', nil, nil, nil, B.time)
	check(assistClient.paintAssist == nil and assistClient.paintAssistVisible == nil
		and assistClient.paintAssistIndex == nil and assistClient.paintAssistCoverage == nil,
		'continuing EnterView clears stale paintAssist state before next session notice')

	curvedModel:Destroy()
	B.workspace.CurrentCamera = nil
end

-- 进度权威对齐与脱节重涂上报：避免 localProgress 虚高在 99%/100% 与服务端真实进度间来回跳变，且允许脱节后重涂被本地标记的图腾格。
do
	local Curve = require('./CurvedSurface')
	local Data = require('./BodySurfaceData')
	local MaskData = require('./RuneTotemMaskData')
	local TotemConfig = require('./RuneTotemConfig')
	local PaintCtrl = require('./ClientPaintController')
	local desyncClient = client()
	local recordedProgress = {}
	desyncClient.ui.SetProgress = function(_, p)
		table.insert(recordedProgress, p)
	end
	desyncClient.Paint = function() return desyncClient.pointer end
	desyncClient.Carried = function() return {} end
	desyncClient.Held = function() return nil end
	desyncClient.ShoulderOccupied = function() return false end
	desyncClient.CancelHitFeedback = function() end
	desyncClient.ui.CanShowPaintAssist = function() return false end

	local curvedModel = R.Instance.new('Model')
	curvedModel:SetAttribute('SurfaceVersion', Curve.Version)
	local torso = R.Instance.new('Part')
	torso.Name, torso.Size, torso.CFrame = 'UpperTorso', Data.Parts.UpperTorso.size, C.identity
	torso:SetAttribute('SurfaceVersion', Curve.Version)
	torso:SetAttribute('Paintable', true)
	torso.Parent = curvedModel

	local totemId = TotemConfig.GetDefaultId()
	local mask = MaskData.Get(totemId)
	local item = { id = 'body', model = curvedModel, progress = 0.57, totemId = totemId }
	desyncClient.items['body'] = item
	desyncClient.bodies.GetPaintModel = function() return curvedModel end
	desyncClient.paintTotemId = totemId
	desyncClient.localProgress = 0.99
	desyncClient.localTotemCoveredCount = 500
	desyncClient.paintAssist = { samples = {}, sweep = false, coveredCount = 280 }
	desyncClient.pendingCoverage = nil
	desyncClient.paintSamples = {}

	-- 模拟收到 PaintPose（pendingCoverage 已清空，paintAssist 已更新）
	PaintCtrl.SyncLocalProgressFromServer(desyncClient, 0.57, false)
	check(math.abs(desyncClient.localProgress - 0.57) < 1e-6,
		'SyncLocalProgressFromServer converges inflated localProgress to authoritative server progress when idle')
	check(desyncClient.localTotemDesynced == true,
		'SyncLocalProgressFromServer marks localTotemDesynced when server lags behind local prediction')
	check(desyncClient.localTotemCoveredCount == 280,
		'SyncLocalProgressFromServer aligns localTotemCoveredCount to server assist coveredCount when lagging')

	-- 下一帧即使再次发起新请求（pendingCoverage 非空），UI 进度与提示也不应跳回 99% 或显示 PaintAssistConfirm
	desyncClient.pendingCoverage = { action = 'Paint', session = 'session', sequence = 9, samples = {} }
	table.clear(recordedProgress)
	B.time += 0.1
	desyncClient:Update(1 / 60)
	check(#recordedProgress > 0 and math.abs(recordedProgress[#recordedProgress] - 0.57) < 1e-6,
		'UI progress stays converged at 0.57 instead of bouncing back to 0.99 on new pending request')
	check(not desyncClient.textLog.PaintHintText or desyncClient.textLog.PaintHintText.textId ~= 'PaintAssistConfirm',
		'PaintHintText does not falsely show PaintAssistConfirm at 57%')

	-- 脱节状态下重涂已被本地标记的图腾格，仍应将样本入队上报服务端且不虚增 localProgress
	local cellIdx = mask.partCells[1] and mask.partCells[1].cells[1]
	local sample = Curve.Intersect(torso, R.Vector3.new(0, 0, -5), R.Vector3.zAxis, 10)
	assert(sample, 'desync test fixture must hit UpperTorso')
	local restPoint = Curve.PaintRestPoint(torso, Curve.Point(torso, sample))
	MaskData.StampCircle(mask, restPoint.X, restPoint.Y, Config.Paint.Brush.Radius, desyncClient.localTotemCovered, Curve.RestScale(torso), torso.Name)
	local preProgress = desyncClient.localProgress
	local preCount = desyncClient.localTotemCoveredCount
	table.clear(desyncClient.paintSamples)

	B.workspace.CurrentCamera = {
		CFrame = C.new(0, 0, 10),
		ViewportSize = R.Vector2.new(1920, 1080),
		ViewportPointToRay = function()
			return R.Ray.new(R.Vector3.new(0, 0, 10), -R.Vector3.zAxis)
		end,
	}
	local prevResolve = B.resolve
	B.resolve = {
		cast = function(_, point)
			return { point = point, localPoint = Curve.Point(torso, sample), sample = sample }
		end,
	}
	desyncClient.presentation.model = curvedModel
	desyncClient.presentation.orientation = C.identity
	desyncClient.presentation.geometry = { radius = 2.5, center = R.Vector3.zero }
	desyncClient.pointer = R.Vector2.new(960, 540)
	desyncClient.drawPointer = R.Vector2.new(960, 540)
	desyncClient.drawing = true
	desyncClient.brushFrame = nil
	desyncClient:SamplePaint(B.time)
	B.resolve = prevResolve
	check(#desyncClient.paintSamples > 0,
		'desynced client still queues re-painted covered totem samples for server verification')
	check(desyncClient.localProgress == preProgress and desyncClient.localTotemCoveredCount == preCount,
		'desynced re-paint does not inflate localProgress or localTotemCoveredCount')

	-- 恢复同步后清除脱节标记
	desyncClient.pendingCoverage = nil
	table.clear(desyncClient.paintSamples)
	desyncClient.localProgress = 0.99
	desyncClient.paintAssist = { samples = {}, sweep = false, coveredCount = 500 }
	PaintCtrl.SyncLocalProgressFromServer(desyncClient, 0.99, false)
	check(desyncClient.localTotemDesynced == false,
		'SyncLocalProgressFromServer clears localTotemDesynced once server catches up')

	-- Suppress unused variable warning in strict-ish checks
	check(cellIdx ~= nil, 'default totem mask contains partCells')
	curvedModel:Destroy()
	B.workspace.CurrentCamera = nil
end

-- 契约收印时序、同会话去重、二次简洁演出及强制退出清理。
do
	local ritualClient = client()
	local calls = {}
	local cancels = 0
	ritualClient.view.PlayCompleteBurst = function(_, _, _, full)
		table.insert(calls, full)
		return if full then 1.35 else 0.55
	end
	ritualClient.view.CancelRitual = function()
		cancels += 1
	end
	table.clear(Net.requests)
	ritualClient:OnNotice({ kind = 'FinishPaint', session = 'session', id = 'body' })
	check(#calls == 1 and calls[1] == true, 'first FinishPaint triggers full completion ritual')
	check(ritualClient.completeRitualEnds ~= nil and math.abs(ritualClient.completeRitualEnds - (B.time + 1.35)) < 1e-6,
		'completeRitualEnds waits for the full returned ritual duration instead of truncating at tremor seconds')
	ritualClient:Update(1 / 60)
	local endSentEarly = false
	for _, r in Net.requests do
		if r.action == 'EndPaint' then endSentEarly = true end
	end
	check(not endSentEarly, 'EndPaint is held until full ritual duration expires')

	-- 同一 session 重复触发完成演出必须幂等跳过。
	ritualClient:OnNotice({ kind = 'FinishPaint', session = 'session', id = 'body' })
	check(#calls == 1, 'duplicate TriggerCompletionRitual in the same session is ignored')

	-- 新 session 第二次完成传入 full == false。
	ritualClient.session = 'second-session'
	ritualClient.visualClosing = false
	ritualClient:OnNotice({ kind = 'FinishPaint', session = 'second-session', id = 'body' })
	check(#calls == 2 and calls[2] == false, 'second session completion passes full=false')
	check(ritualClient.completeRitualEnds ~= nil and math.abs(ritualClient.completeRitualEnds - (B.time + 0.55)) < 1e-6,
		'short completion ritual sets completeRitualEnds to returned 0.55s duration')

	-- ExitView 强制取消视觉层，防止手动退出/死亡/重置残留覆盖层。
	local cancelsBeforeExit = cancels
	ritualClient:ExitView()
	check(cancels == cancelsBeforeExit + 1, 'ExitView calls CancelRitual to prevent leftover vision overlay')
end

-- 验证大区完成判定：仅涂满核心腿/臂部件即可触发，且传入 visualParts 包含对应的脚/手。
do
	local PaintCtrl = require('./ClientPaintController')
	local Curve = require('./CurvedSurface')
	local Data = require('./BodySurfaceData')
	local MaskData = require('./RuneTotemMaskData')
	local TotemConfig = require('./RuneTotemConfig')

	local regClient = client()
	local triggered = {}
	regClient.view.TriggerRegionComplete = function(_, _, partNames)
		table.insert(triggered, partNames)
	end
	regClient.view.DrawLocal = function() return 0 end

	local regModel = R.Instance.new('Model')
	regModel:SetAttribute('SurfaceVersion', Curve.Version)
	for _, name in { 'UpperTorso', 'LowerTorso', 'LeftUpperArm', 'LeftLowerArm', 'LeftHand', 'LeftUpperLeg', 'LeftLowerLeg', 'LeftFoot' } do
		local p = R.Instance.new('Part')
		p.Name, p.Size, p.CFrame = name, Data.Parts[name].size, C.new(Data.Parts[name].restOffset)
		p:SetAttribute('SurfaceVersion', Curve.Version)
		p:SetAttribute('Paintable', true)
		p.Parent = regModel
	end

	local totemId = TotemConfig.GetDefaultId()
	local mask = MaskData.Get(totemId)
	local covered = {}
	local targetParts = { LeftUpperLeg = true, LeftLowerLeg = true, LeftUpperArm = true, LeftLowerArm = true }
	for _, entry in mask.partCells do
		if targetParts[entry.id] then
			for _, idx in entry.cells do
				covered[idx] = true
			end
		end
	end
	local legPart = regModel:FindFirstChild('LeftLowerLeg')
	local sample = Curve.Intersect(legPart, R.Vector3.new(0, 0, -5), R.Vector3.zAxis, 10)
	assert(sample, 'region test fixture must hit LeftLowerLeg')

	regClient.bodies.GetPaintModel = function() return regModel end
	regClient.presentation.model = regModel
	regClient.presentation.orientation = C.identity
	regClient.presentation.geometry = { radius = 2.5, center = R.Vector3.zero }
	regClient.paintTotemId = totemId
	regClient.localTotemCovered = covered
	regClient.localTotemCoveredCount = 1
	regClient.completedPaintRegions = {}
	regClient.completedPaintRegionCount = 0
	regClient.pointer = R.Vector2.new(960, 540)
	regClient.drawPointer = R.Vector2.new(960, 540)
	regClient.drawing = true
	regClient.brushFrame = nil
	B.workspace.CurrentCamera = {
		CFrame = C.new(0, 0, 10),
		ViewportSize = R.Vector2.new(1920, 1080),
	}
	-- 构造一次返回 addedValue > 0 的局部采样（借助未覆盖的一格 UpperTorso 驱动 SamplePaint 触发 CheckAndTriggerRegionCompletions）。
	local triggerTorso = regModel:FindFirstChild('UpperTorso')
	local torsoSample = Curve.Intersect(triggerTorso, R.Vector3.new(0, 0, -5), R.Vector3.zAxis, 10)
	assert(torsoSample, 'region test fixture must hit UpperTorso')
	local prevResolve = B.resolve
	local prevStamp = MaskData.StampCircle
	local prevPlayHandle = B.Sound.PlayHandle
	MaskData.StampCircle = function() return 1 end
	B.Sound.PlayHandle = function() return nil end
	B.resolve = {
		cast = function(_, point)
			return { point = point, localPoint = Curve.Point(triggerTorso, torsoSample), sample = torsoSample }
		end,
	}
	regClient:SamplePaint(B.time)
	MaskData.StampCircle = prevStamp
	B.Sound.PlayHandle = prevPlayHandle
	B.resolve = prevResolve

	local sawFoot, sawHand = false, false
	for _, list in triggered do
		local hasLeg, hasFoot, hasArm, hasHand = false, false, false, false
		for _, n in list do
			if n == 'LeftLowerLeg' then hasLeg = true end
			if n == 'LeftFoot' then hasFoot = true end
			if n == 'LeftLowerArm' then hasArm = true end
			if n == 'LeftHand' then hasHand = true end
		end
		if hasLeg and hasFoot then sawFoot = true end
		if hasArm and hasHand then sawHand = true end
	end
	check(sawFoot, 'completing LeftLeg core parts triggers visualParts containing LeftFoot')
	check(sawHand, 'completing LeftArm core parts triggers visualParts containing LeftHand')
	regModel:Destroy()
	B.workspace.CurrentCamera = nil
end
print('PASS: '..count..' production paint client lifecycle assertions')
