-- 正式画符服务的离线回归：序号、姿态、遮挡、完成与笔划预算
local Roblox = require('@lune/roblox')
local C = Roblox.CFrame
local Painting = require('./Painting')
local Config = require('./GameConfig')
local Surface = require('./PaintSurface')
local Rotation = require('./PaintRotation')
local World = require('./PaintingWorld')
local checks = 0
local function check(value, message) assert(value, message); checks += 1 end
local container = Roblox.Instance.new('Model')
local model = {}
local part = Roblox.Instance.new('Part')
part.Name, part.Size = 'UpperTorso', Roblox.Vector3.new(2,2,1)
part.CFrame = Roblox.CFrame.identity
part:SetAttribute('Paintable',true)
part.Parent = container
function model:FindFirstChild(name) return container:FindFirstChild(name) end
function model:PivotTo(frame) part.CFrame = frame end
World.part = part
local session = { token = 'session', sequence = 0, last = 0, orientation = C.identity }
local item = { model = model, covered = {}, area = 0, totalArea = 100, paintSeconds = 0, progress = 0, strokes = {}, strokePoints = 0 }
local sample = { part = 'UpperTorso', face = 1, u = .5, v = .5 }
local request = { sequence = 1, orientation = C.identity, samples = {sample} }
local origin = Roblox.Vector3.new(0,0,-10)
local pose = Roblox.CFrame.identity
local first = Painting.Apply(session,item,request,pose,origin,.1)
check(first and first.stroke and #first.stroke.samples == 1,'accepted samples retain continuous stroke coordinates')
check(item.area > 0 and item.progress > 0,'visible accepted sample adds coverage')
local area = item.area
check(Painting.Apply(session,item,request,pose,origin,.2) == nil,'duplicate sequence rejected')
check(item.area == area and #item.strokes == 1,'duplicate does not append strokes or coverage')
request.sequence = 2
Painting.Apply(session,item,request,pose,origin,.2)
check(item.area == area,'repainting does not increase progress')
World.visible = false
request.sequence = 3
local smallTurn = C.Angles(0,.1,0)
request.orientation = smallTurn
check(Config.PaintRotationEnabled == false, 'PaintRotationEnabled defaults to false')
local lockedTurn = Painting.Apply(session,item,request,pose,origin,.25)
check(lockedTurn and not lockedTurn.stroke and session.orientation==C.identity,'disabled PaintRotationEnabled keeps server orientation locked at identity')
Config.PaintRotationEnabled = true
request.sequence = 4
local occluded = Painting.Apply(session,item,request,pose,origin,.3)
check(occluded and not occluded.stroke and session.orientation==smallTurn,'occluded sample leaves no stroke while display still rotates')
check(item.area == area,'occlusion cannot paint through body')
World.visible = true
local back = C.Angles(0,math.pi,0)
request.sequence, request.orientation = 5, back
request.samples = {
	{part='UpperTorso', face=1, u=.5, v=.5, orientation=C.identity},
	{part='UpperTorso', face=2, u=.5, v=.5, orientation=back},
	{part='UpperTorso', face=2, u=.5, v=.5, orientation=C.identity},
}
local fast = Painting.Apply(session,item,request,pose,origin,.4)
check(fast and fast.stroke and #fast.stroke.samples == 2 and fast.stroke.samples[2].face == 2,
	'front and back use their own sampled poses and the hidden face is rejected')
check(session.orientation==back and item.area>area,'back paint adds coverage and updates table orientation')
request.sequence, request.orientation = 6, C.identity
request.samples = {sample}
item.totalArea = item.area / Config.PaintTarget
local complete = Painting.Apply(session,item,request,pose,origin,.5)
check(complete and complete.complete and item.progress == 1 and item.paintSeconds < 12,'coverage completes without hidden 12 second gate')
item.strokePoints = Config.PaintStrokePointBudget
request.sequence = 7
local capped = Painting.Apply(session,item,request,pose,origin,.6)
check(capped and not capped.stroke and item.strokePoints == Config.PaintStrokePointBudget,'visual budget remains bounded independently of coverage')
local combined = C.Angles(.7,-.3,.4)
request.sequence, request.orientation, request.samples = 8, combined, {}
local beforeEmpty = item.area
local empty = Painting.Apply(session,item,request,pose,origin,.7)
check(empty and not empty.stroke and item.area == beforeEmpty,'pose-only batch cannot award coverage')
check(session.orientation == combined,'pose-only batch publishes complete orientation')
request.sequence = 7
request.orientation = C.identity
check(Painting.Apply(session,item,request,pose,origin,.8) == nil and session.orientation == combined,'old batch cannot roll pose back')
local originalTarget = Config.PaintTarget
item.totalArea = item.area / 0.4
Config.PaintTarget = 0.8
request.sequence = 9
local partial = Painting.Apply(session,item,request,pose,origin,.9)
check(partial and not partial.complete and math.abs(item.progress-.5)<1e-6,'changing the target changes the completion threshold')
Config.PaintTarget = originalTarget
Painting.SetPose(session,item,pose,C.identity)
check(part.CFrame.Position.Magnitude<1e-5 and part.CFrame.LookVector:Dot(Roblox.Vector3.new(0,0,-1))>.99999,
	'reset restores the original orientation')
-- 服务端与笔尖使用同一个可见网格，物理碰撞壳不可将前臂画穿到躯干。
local Curve=require('./CurvedSurface')
local mesh=Roblox.Instance.new('Model')
local function meshPart(name,z)
	local p=Roblox.Instance.new('Part')
	p.Name,p.Size,p.CFrame=name,Roblox.Vector3.one,C.new(0,0,z)
	p:SetAttribute('SurfaceVersion',Curve.Version);p:SetAttribute('Paintable',true);p.Parent=mesh
	return p
end
local arm=meshPart('LeftUpperArm',-2)
local chest=meshPart('UpperTorso',0)
local blocked=Curve.Intersect(chest,origin,Roblox.Vector3.zAxis,20)
local front=Curve.Intersect(arm,arm.CFrame:PointToObjectSpace(origin),Roblox.Vector3.zAxis,20)
World.visible=false
item.model,item.area,item.covered,item.strokePoints,item.totalArea=mesh,0,{},0,100
session.orientation=C.identity
local exact=Painting.Apply(session,item,{sequence=10,orientation=C.identity,samples={blocked,front}},pose,origin,1)
check(exact and exact.stroke and #exact.stroke.samples==1 and exact.stroke.samples[1].part==arm.Name and item.area>0,'exact frontmost curved mesh wins on server independent of collision shell')
-- 超出线段预算后的 packedInk 样本按 InkCenter 量子化盖章，不跨点插值，与客户端位图对齐。
local function visibleArm(x)
	local dir=(Roblox.Vector3.new(x,0,-2)-origin).Unit
	local hit=Curve.FirstHit(Curve.BodyMesh(mesh),origin,dir,20)
	assert(hit and hit.part==arm.Name,'packedInk fixture requires visible arm hit')
	return hit
end
local leftPacked,rightPacked=visibleArm(-.14),visibleArm(.14)
leftPacked.packedInk,rightPacked.packedInk=true,true
item.area,item.covered,item.strokePoints=0,{},0
local packedResult=Painting.Apply(session,item,{sequence=11,orientation=C.identity,samples={leftPacked,rightPacked}},pose,origin,1.1)
local expectedCovered,expectedArea={},0
for _,s in {leftPacked,rightPacked} do
	local q=table.clone(s)
	q.u,q.v=Curve.InkCenter(s.u,s.v)
	local _,added=Surface.Stamp(arm,q,expectedCovered)
	expectedArea+=added
end
local sameCells=true
for k in item.covered do if not expectedCovered[k] then sameCells=false;break end end
for k in expectedCovered do if not item.covered[k] then sameCells=false;break end end
check(packedResult and math.abs(item.area-expectedArea)<1e-6 and sameCells,'packedInk stamps only quantized InkCenter cells without segment interpolation')
local leftPlain,rightPlain=visibleArm(-.14),visibleArm(.14)
item.area,item.covered,item.strokePoints=0,{},0
Painting.Apply(session,item,{sequence=12,orientation=C.identity,samples={leftPlain,rightPlain}},pose,origin,1.2)
check(item.area>expectedArea,'non-packed adjacent curved samples still interpolate across the gap')
-- 旋转横截面采样（slice=true）允许被手臂遮挡的躯干凹处落墨，同时拒绝未旋转时的背面采样。
local sliceOccluded = table.clone(blocked)
sliceOccluded.slice = true
local backPoint = Curve.Intersect(chest, Roblox.Vector3.new(0, 0, 10), -Roblox.Vector3.zAxis, 20)
assert(backPoint, 'back point fixture')
local sliceBack = table.clone(backPoint)
sliceBack.slice = true
item.area, item.covered, item.strokePoints = 0, {}, 0
local sliceResult = Painting.Apply(session, item, { sequence = 13, orientation = C.identity, samples = { sliceOccluded, sliceBack } }, pose, origin, 1.3)
check(sliceResult and sliceResult.stroke and #sliceResult.stroke.samples == 1 and sliceResult.stroke.samples[1].part == chest.Name and item.area > 0,
	'slice mode accepts concave front-hemisphere surface occluded by limb and rejects unrotated back side')
-- 旋转连续采样即使每点 orientation 不同，服务端仍保留同面线段补采样。
local rotA = table.clone(leftPlain)
local rotB = table.clone(rightPlain)
rotA.slice, rotB.slice = true, true
rotA.orientation = C.identity
rotB.orientation = C.Angles(0, 0.02, 0)
item.area, item.covered, item.strokePoints = 0, {}, 0
Painting.Apply(session, item, { sequence = 14, orientation = C.identity, samples = { rotA, rotB } }, pose, origin, 1.4)
check(item.area > expectedArea, 'rotating consecutive samples keep server segment interpolation instead of resetting previous')
Config.PaintRotationEnabled = false
check(Config.BrushRadius > 0 and Config.PaintTarget > 0 and Config.PaintTarget <= 1 and Config.PaintFlatTarget > 0 and Config.PaintFlatTarget <= 1,
	'paint coverage parameters stay within valid ranges')
do
	World.visible = true
	World.part = part
	part.CFrame = C.identity
	local flatSession = { token = 'flat-session', sequence = 0, last = 0, orientation = C.identity }
	local flatItem = { model = model, covered = {}, area = 0, totalArea = 100, paintSeconds = 0, progress = 0, strokes = {}, strokePoints = 0 }
	local flatRes = Painting.Apply(flatSession, flatItem, {
		sequence = 1,
		samples = { { part = 'UpperTorso', face = 1, u = .5, v = .5 } },
	}, pose, origin, .1)
	check(flatRes and flatRes.stroke and #flatRes.stroke.samples == 1 and flatRes.stroke.samples[1].orientation == nil,
		'flat mode accepts samples without orientation')
	check(math.abs(flatItem.progress - math.min(flatItem.area / (flatItem.totalArea * Config.PaintFlatTarget), 1)) < 1e-6,
		'flat mode computes progress against Config.PaintFlatTarget')

	flatItem.totalArea = flatItem.area / Config.PaintFlatTarget
	local doneFlat = Painting.Apply(flatSession, flatItem, {
		sequence = 3,
		orientation = C.identity,
		samples = {},
	}, pose, origin, .3)
	check(doneFlat and doneFlat.complete and flatItem.progress == 1 and not flatItem.paintFlipped,
		'flat non-curved mode completes cleanly without auto-flip')

	flatItem.totalArea = flatItem.area / (Config.PaintTarget * 0.5)
	Config.PaintRotationEnabled = true
	local rotCheck = Painting.Apply(flatSession, flatItem, { sequence = 4, orientation = C.identity, samples = {} }, pose, origin, .4)
	check(rotCheck and not rotCheck.complete and math.abs(flatItem.progress - 0.5) < 1e-6,
		'rotation mode switches threshold back to Config.PaintTarget')
	Config.PaintRotationEnabled = false

	-- 真实曲面模型按 RuneTotemMaskData 96×96 图腾位图计分：画在图腾外进度为 0；覆盖率达 90% 时自动满格完成，全程不翻面。
	local MaskData = require('./RuneTotemMaskData')
	local Data = require('./BodySurfaceData')
	local totemMesh = Roblox.Instance.new('Model')
	totemMesh:SetAttribute('SurfaceVersion', Curve.Version)
	local totemTorso = Roblox.Instance.new('Part')
	totemTorso.Name, totemTorso.Size, totemTorso.CFrame = 'UpperTorso', Data.Parts.UpperTorso.size, C.identity
	totemTorso:SetAttribute('SurfaceVersion', Curve.Version)
	totemTorso:SetAttribute('Paintable', true)
	totemTorso:SetAttribute('RestPose', C.Angles(0, math.pi, 0))
	totemTorso.Parent = totemMesh
	local footRest = Data.Parts.LeftFoot.restOffset - Data.Parts.UpperTorso.restOffset
	local totemFoot = Roblox.Instance.new('Part')
	totemFoot.Name, totemFoot.Size, totemFoot.CFrame = 'LeftFoot', Data.Parts.LeftFoot.size, C.new(footRest)
	totemFoot:SetAttribute('SurfaceVersion', Curve.Version)
	totemFoot:SetAttribute('Paintable', true)
	totemFoot.Parent = totemMesh
	local totemOrigin = Roblox.Vector3.new(0, 0, 10)
	local totemSession = { token = 'totem-session', sequence = 0, last = 0, orientation = C.identity }
	local totemItem = {
		model = totemMesh,
		covered = {},
		totemId = Config.RuneTotemDefaultId,
		totemCovered = {},
		totemCoveredCount = 0,
		area = 0,
		totalArea = 100,
		paintSeconds = 0,
		progress = 0,
		strokes = {},
		strokePoints = 0,
		poseBody = { UpperTorso = C.identity },
	}
	World.part = totemTorso
	local mask = MaskData.Get(Config.RuneTotemDefaultId)
	local ox, oy = Data.Parts.UpperTorso.restOffset.X, Data.Parts.UpperTorso.restOffset.Y
	local validX, validY = 0, 0
	local foundValid = false
	for gy = 0, mask.gridSize - 1 do
		for gx = 0, mask.gridSize - 1 do
			if MaskData.IsValidCell(mask, gx, gy) then
				local rx = mask.minX + (gx + 0.5) / mask.gridSize * (mask.maxX - mask.minX)
				local ry = mask.minY + (gy + 0.5) / mask.gridSize * (mask.maxY - mask.minY)
				if math.abs(rx - ox) <= totemTorso.Size.X * 0.30 and math.abs(ry - oy) <= totemTorso.Size.Y * 0.30 then
					validX, validY = rx, ry
					foundValid = true
					break
				end
			end
		end
		if foundValid then break end
	end
	assert(foundValid, 'totem mask fixture must intersect UpperTorso front bounds')
	local hitInside = Curve.Intersect(totemTorso, Roblox.Vector3.new(validX - ox, validY - oy, 10), -Roblox.Vector3.zAxis, 20)
	assert(hitInside, 'totem torso front intersect fixture')
	local resInside = Painting.Apply(totemSession, totemItem, { sequence = 1, samples = { hitInside } }, pose, totemOrigin, .1)
	check(resInside and (totemItem.totemCoveredCount or 0) > 0 and totemItem.progress > 0 and not totemItem.paintFlipped,
		'curved totem mode scores hits inside totem grid without flipping')

	-- 从 LeftFoot 正面三角面中找一处位于图腾之外的点，验证画在图腾外计数不增加
	local outOfTotem = nil
	local gFoot = Curve.Geometry(totemFoot)
	for _, tri in gFoot.triangles do
		if tri.allowed and tri.normal.Z >= 0.4 then
			local cLocal = (tri.a + tri.b + tri.c) / 3
			local rest = Curve.ToModelRest('LeftFoot', cLocal)
			if not MaskData.HasAnyValidCell(mask, rest.X, rest.Y, Config.BrushRadius) then
				local worldPoint = totemFoot.CFrame:PointToWorldSpace(cLocal)
				local hitOrigin = Roblox.Vector3.new(worldPoint.X, worldPoint.Y, 10)
				local cand = Curve.Intersect(totemFoot, totemFoot.CFrame:PointToObjectSpace(hitOrigin), -Roblox.Vector3.zAxis, 20)
				if cand then
					local restCand = Curve.ToModelRest('LeftFoot', Curve.Point(totemFoot, cand))
					if not MaskData.HasAnyValidCell(mask, restCand.X, restCand.Y, Config.BrushRadius) then
						outOfTotem = { sample = cand, origin = hitOrigin }
						break
					end
				end
			end
		end
	end
	assert(outOfTotem ~= nil, 'out-of-totem fixture must be on limb outside totem')
	local beforeCount = totemItem.totemCoveredCount
	local beforeProg = totemItem.progress
	Painting.Apply(totemSession, totemItem, { sequence = 2, samples = { outOfTotem.sample } }, pose, outOfTotem.origin, .2)
	check(totemItem.totemCoveredCount == beforeCount and totemItem.progress == beforeProg,
		'curved totem mode ignores strokes outside totem cells')

	-- 验证：若总覆盖达标但任一独立部位（例如 RightLowerLeg）未达最低比例，不会提前完成，进度钳制在 0.99
	local thresholdCount = math.ceil(mask.totalCells * Config.RuneCompleteThreshold)
	local missingLegCovered = {}
	for _, entry in mask.partCells do
		if entry.id ~= 'RightLowerLeg' then
			for _, idx in entry.cells do
				missingLegCovered[idx] = true
			end
		end
	end
	check(not MaskData.ArePartsCovered(mask, missingLegCovered, Config.RunePartMinCoverage),
		'leaving an entire limb uncovered fails per-part coverage check')
	check(MaskData.ComputeProgress(thresholdCount, mask.totalCells, Config.RuneCompleteThreshold, mask, missingLegCovered, Config.RunePartMinCoverage) == 0.99,
		'ComputeProgress clamps at 0.99 when total threshold is met but a limb is incomplete')

	-- 模拟达到 97% 阈值且 10 个部位均达 >=85%：先填满所有非 UpperTorso 部位，再把余量留给 UpperTorso 最终落笔推过完成阈值
	local finalTargetX, finalTargetY = validX, validY
	local upperCells = nil
	for _, entry in mask.partCells do
		if entry.id == 'UpperTorso' then
			upperCells = entry.cells
		else
			for _, idx in entry.cells do
				if not totemItem.totemCovered[idx] and totemItem.totemCoveredCount < thresholdCount - 1 then
					totemItem.totemCovered[idx] = true
					totemItem.totemCoveredCount += 1
				end
			end
		end
	end
	if upperCells then
		for _, idx in upperCells do
			local gy = math.floor(idx / mask.gridSize)
			local gx = idx - gy * mask.gridSize
			local rx = mask.minX + (gx + 0.5) / mask.gridSize * (mask.maxX - mask.minX)
			local ry = mask.minY + (gy + 0.5) / mask.gridSize * (mask.maxY - mask.minY)
			if math.abs(rx - ox) <= totemTorso.Size.X * 0.25 and math.abs(ry - oy) <= totemTorso.Size.Y * 0.25 then
				finalTargetX, finalTargetY = rx, ry
			elseif not totemItem.totemCovered[idx] and totemItem.totemCoveredCount < thresholdCount - 1 then
				totemItem.totemCovered[idx] = true
				totemItem.totemCoveredCount += 1
			end
		end
		for _, idx in upperCells do
			if totemItem.totemCoveredCount >= thresholdCount - 1 then break end
			local gy = math.floor(idx / mask.gridSize)
			local gx = idx - gy * mask.gridSize
			local rx = mask.minX + (gx + 0.5) / mask.gridSize * (mask.maxX - mask.minX)
			local ry = mask.minY + (gy + 0.5) / mask.gridSize * (mask.maxY - mask.minY)
			if (math.abs(rx - finalTargetX) > 0.25 or math.abs(ry - finalTargetY) > 0.25) and not totemItem.totemCovered[idx] then
				totemItem.totemCovered[idx] = true
				totemItem.totemCoveredCount += 1
			end
		end
	end
	local finalHit = Curve.Intersect(totemTorso, Roblox.Vector3.new(finalTargetX - ox, finalTargetY - oy, 10), -Roblox.Vector3.zAxis, 20)
	assert(finalHit, 'final totem hit fixture')
	local finalRes = Painting.Apply(totemSession, totemItem, { sequence = 3, samples = { finalHit } }, pose, totemOrigin, .3)
	check(finalRes and finalRes.complete and totemItem.progress == 1 and not totemItem.paintFlipped,
		'curved totem completes at >=97% threshold and all parts >=85% with auto-fill to 100% and zero flipping')
	totemMesh:Destroy()
end
local sourceInk=Curve.CopyInk(nil)
Curve.MarkInk(sourceInk,.2,.2)
local mergedInk=Curve.MergeInk(nil,sourceInk)
Curve.MarkInk(sourceInk,.6,.2)
local mergedCount=0
Curve.EachInk(mergedInk,function() mergedCount+=1 end)
check(mergedCount==1,'MergeInk copies initial buffer instead of aliasing caller storage')
mesh:Destroy()
container:Destroy()
print(string.format('PASS: %d painting assertions (production module; mocked raycast boundary)',checks))
