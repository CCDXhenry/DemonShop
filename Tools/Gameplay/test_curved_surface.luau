-- 曲面规则回归：重心坐标、真实面积、接缝去重、协议拒绝及渲染数据映射
local Roblox=require('@lune/roblox')
local Vector2,Vector3=Roblox.Vector2,Roblox.Vector3
local Config=require('./GameConfig')
local Curve=require('./CurvedSurface')
local Data=require('./BodySurfaceData')
local Surface=require('./PaintSurface')
local Rules=require('./VisualRules')
local RuneRules=require('./RuneStampRules')
local count=0
local function check(value,message) assert(value,message);count+=1 end
local allArea=0
local allFrontArea, allBackArea = 0, 0
for name,data in Data.Parts do
 local part=Roblox.Instance.new('Part')
 part.Name,part.Size=name,data.size
 part:SetAttribute('SurfaceVersion',Curve.Version)
 part:SetAttribute('Paintable',true)
 local geometry=Curve.Geometry(part)
 check(#geometry.triangles==#data.triangles and #geometry.triangles>0,'triangle count '..name)
 check(geometry.total>0,'positive area '..name)
 allArea+=geometry.total
 local fTotal, bTotal = Curve.FlatSideTotals(part)
 check(fTotal > 0 and bTotal > 0 and fTotal + bTotal < geometry.total, 'flat front/back totals positive and exclude sidewalls '..name)
 allFrontArea += fTotal
 allBackArea += bTotal
 for _,fraction in {.1,.33,.53,.77} do
  local index=math.ceil(#geometry.triangles*fraction)
  local sample={part=name,face=1,u=.2,v=.35,triangle=index,surfaceVersion=Curve.Version}
  check(Curve.Valid(part,sample),'valid barycentric '..name)
  local point=Curve.Point(part,sample)
  local projected=Curve.ProjectLocal(part,point)
  check((Curve.Point(part,projected)-point).Magnitude<.0001,'projection roundtrip '..name)
  local uv=Curve.UV(name,index,sample.u,sample.v)
  check(uv.X>=0 and uv.X<=1 and uv.Y>=0 and uv.Y<=1,'atlas bounds '..name)
 end
 for _,axis in {Vector3.xAxis,Vector3.yAxis,Vector3.zAxis,-Vector3.yAxis} do
  local hit,depth=Curve.Intersect(part,axis*4,-axis,8)
  check(hit and Surface.IsPaintSample(part,hit) and (Curve.Point(part,hit)-axis*(4-depth)).Magnitude<.0001,'visible mesh cap and exact intersection '..name)
 end
 local covered={}
 local sample=Curve.ProjectLocal(part,Vector3.new(0,0,-part.Size.Z/2))
 local _,first=Surface.Stamp(part,sample,covered)
 local _,second=Surface.Stamp(part,sample,covered)
 check(first>0 and second==0,'coverage idempotent '..name)
 local total=0
 for _,direction in {Vector3.xAxis,-Vector3.xAxis,Vector3.yAxis,-Vector3.yAxis,Vector3.zAxis,-Vector3.zAxis} do
  local facing=Curve.ProjectLocal(part,direction*part.Size*.5)
  local _,area=Curve.Stamp(part,facing,covered,10)
  total+=area
 end
 check(math.abs(total+first-geometry.total)<.0001,'true area conservation '..name)
 check(not Curve.Valid(part,{part=name,face=1,u=.8,v=.8,triangle=1,surfaceVersion=Curve.Version}),'reject outside triangle '..name)
 part:Destroy()
end
check(allArea>20 and allArea<60,'body area scale')
check(allFrontArea > 10 and allBackArea > 10 and allFrontArea + allBackArea < allArea,'flat side totals across full body stay strictly below 3D total')

do
	local limb = Roblox.Instance.new('Part')
	limb.Name, limb.Size = 'LeftLowerArm', Data.Parts.LeftLowerArm.size
	limb:SetAttribute('SurfaceVersion', Curve.Version)
	limb:SetAttribute('Paintable', true)
	local g = Curve.Geometry(limb)
	local rim = Curve.ProjectLocal(limb, Vector3.new(limb.Size.X * 0.48, 0, -limb.Size.Z * 0.1))
	local negZCov, posZCov = {}, {}
	Curve.Stamp(limb, rim, negZCov, Config.Paint.Brush.Radius, 2)
	local negZBleed = false
	for k in negZCov do
		local triIdx = tonumber(string.match(k, ':(%d+):%d+$'))
		if triIdx and g.triangles[triIdx].normal.Z >= Curve.FlatCoverageMinDot then
			negZBleed = true; break
		end
	end
	check(not negZBleed and next(negZCov) ~= nil, 'flatSide=2 (-Z) stamp never covers +Z cells')
	local backRim = Curve.ProjectLocal(limb, Vector3.new(limb.Size.X * 0.48, 0, limb.Size.Z * 0.1))
	Curve.Stamp(limb, backRim, posZCov, Config.Paint.Brush.Radius, 1)
	local posZBleed = false
	for k in posZCov do
		local triIdx = tonumber(string.match(k, ':(%d+):%d+$'))
		if triIdx and -g.triangles[triIdx].normal.Z >= Curve.FlatCoverageMinDot then
			posZBleed = true; break
		end
	end
	check(not posZBleed and next(posZCov) ~= nil, 'flatSide=1 (+Z) stamp never covers -Z cells')
	limb:Destroy()

	local restModel = Roblox.Instance.new('Model')
	local restTorso = Roblox.Instance.new('Part')
	restTorso.Name = 'UpperTorso'
	restTorso.Parent = restModel
	check(Curve.FlatSide(restModel, false) == 2 and Curve.FlatSide(restModel, true) == 1, 'FlatSide defaults to -Z front without RestPose')
	restTorso:SetAttribute('RestPose', Roblox.CFrame.Angles(0, math.pi, 0))
	check(Curve.FlatSide(restModel, false) == 1 and Curve.FlatSide(restModel, true) == 2, 'FlatSide maps 180-deg RestPose front to +Z (side=1) and back to -Z (side=2)')
	restModel:Destroy()
end
local body=Roblox.Instance.new('Model')
local function bodyPart(name,size,z)
 local p=Roblox.Instance.new('Part')
 p.Name,p.Size,p.CFrame=name,size,Roblox.CFrame.new(0,0,z)
 p:SetAttribute('Paintable',true);p:SetAttribute('SurfaceVersion',Curve.Version);p.Parent=body
 return p
end
local torso=bodyPart('UpperTorso',Vector3.new(2,2,2),0)
local hand=bodyPart('LeftHand',Vector3.one*.2,0)
local buried={}
check(math.abs(Curve.ExcludeInterior(body,buried)-Curve.Geometry(hand).total)<.0001,'fully enclosed hand excluded; outer torso remains drawable')
hand.CFrame=Roblox.CFrame.new(0,0,-2)
local hit=Curve.FirstHit(Curve.BodyMesh(body),Vector3.new(0,0,-5),Vector3.zAxis,10)
check(hit and hit.part=='LeftHand','frontmost visible limb wins')
body:Destroy()
local segment={key='s:1',version=1,gesture=1,part='Head',face=1,u=.1,v=.2,glyph=1,angle=0,scale=1,triangle=100,surfaceVersion=Curve.Version}
check(Rules.Validate(segment),'valid curved visual')
local state=Rules.New()
local accepted=Rules.Apply(state,{segment},'s')
check(accepted and accepted[1].triangle==100,'preserve surface coordinate on server')
local invalid=table.clone(segment);invalid.surfaceVersion=999
check(not Rules.Validate(invalid),'reject incompatible version')
invalid=table.clone(segment);invalid.triangle=0/0
check(not Rules.Validate(invalid),'reject NaN triangle')
invalid=table.clone(segment);invalid.u=.9;invalid.v=.9
check(not Rules.Validate(invalid),'reject barycentric outside triangle')
check(Config.Paint.Brush.Radius * 2 == 0.32 and Config.Paint.Rune.MinScale == 0.38,'brush radius and rune min scale match updated config')
local minScaled = table.clone(segment); minScaled.scale = 0.38
check(Rules.Validate(minScaled),'accept rune stamp at RuneMinScale = 0.38')
local tooSmall = table.clone(segment); tooSmall.scale = 0.37
check(not Rules.Validate(tooSmall),'reject rune stamp below RuneMinScale = 0.38')
for _, validSide in { 1, 2 } do
	local seg = table.clone(segment); seg.side = validSide
	check(Rules.Validate(seg), 'accept VisualSegment side=' .. tostring(validSide))
end
for _, badSide in { 0, 3, 1.5, 'front' } do
	local seg = table.clone(segment); seg.side = badSide
	check(not Rules.Validate(seg), 'reject invalid VisualSegment side=' .. tostring(badSide))
end

local sampleTorso = Roblox.Instance.new('Part')
sampleTorso.Name, sampleTorso.Size = 'UpperTorso', Data.Parts.UpperTorso.size
sampleTorso:SetAttribute('SurfaceVersion', Curve.Version)
sampleTorso:SetAttribute('Paintable', true)
local centerSample = Curve.ProjectLocal(sampleTorso, Vector3.new(0, 0, -sampleTorso.Size.Z * 0.5))
local _, stampArea = Surface.Stamp(sampleTorso, centerSample, {})
local _, legacyArea = Curve.Stamp(sampleTorso, centerSample, {}, 0.08)
check(stampArea > 0.08 and stampArea > legacyArea * 3,'0.16 brush radius covers full rune footprint without thin-brush gaps')
sampleTorso:Destroy()

local maskedPart = Roblox.Instance.new('Part')
maskedPart.Name, maskedPart.Size = 'LeftHand', Vector3.new(0.6, 0.6, 0.6)
local maskRows = {}
for x = 0, 7 do
	for y = 0, 7 do
		table.insert(maskRows, if x >= 3 and x <= 4 and y >= 3 and y <= 4 then '1' else '0')
	end
end
maskedPart:SetAttribute('PaintMask1', table.concat(maskRows))
check(RuneRules.FitFlatScale(maskedPart, 1, 0.5, 0.5, Vector2.new(0.6, 0.6)) == 0.38,'masked flat edge falls back to 0.38 scale step')
maskedPart:Destroy()

local edgePart = Roblox.Instance.new('Part')
edgePart.Name, edgePart.Size = 'LeftHand', Vector3.new(0.54, 0.32, 0.67)
local fit40 = RuneRules.FitFlatScale(edgePart, 1, (Config.Paint.Rune.StampSize * 0.2) / 0.54, 0.5, Vector2.new(0.54, 0.32))
check(fit40 ~= nil and math.abs(fit40 - 0.40) < 1e-4,'flat edge accepts 0.40 scale above 0.38 RuneMinScale')
check(RuneRules.FitFlatScale(edgePart, 1, 0.05 / 0.54, 0.5, Vector2.new(0.54, 0.32)) == nil,'flat edge skips below 0.38 RuneMinScale')
edgePart:Destroy()

for _, name in { 'Head', 'LeftHand', 'LeftFoot', 'LowerTorso' } do
	local p = Roblox.Instance.new('Part')
	p.Name, p.Size = name, Data.Parts[name].size
	p:SetAttribute('SurfaceVersion', Curve.Version)
	p:SetAttribute('Paintable', true)
	local offset = if name == 'LeftFoot' then 0 else 0.35
	local rim = Curve.ProjectLocal(p, Vector3.new(p.Size.X * offset, p.Size.Y * offset, -p.Size.Z * 0.45))
	local rimPoint = Curve.Point(p, rim)
	local rimNormal = Curve.Geometry(p).triangles[rim.triangle].normal
	local sc = RuneRules.FitCurvedScale(p, rimPoint, rimNormal, 0)
	check(sc ~= nil and sc >= Config.Paint.Rune.MinScale,'visible limb surface fits rune without returning nil: ' .. name)
	p:Destroy()
end
print('PASS: '..count..' curved surface assertions (production geometry and protocol)')
