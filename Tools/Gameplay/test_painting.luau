-- 正式画符服务的离线回归：序号、姿态、遮挡、完成与笔划预算
local Roblox = require('@lune/roblox')
local C = Roblox.CFrame
local Painting = require('./Painting')
local TotemConfig = require('./RuneTotemConfig')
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
check(Config.Paint.Flip.RotationEnabled == false, 'PaintRotationEnabled defaults to false')
local lockedTurn = Painting.Apply(session,item,request,pose,origin,.25)
check(lockedTurn and not lockedTurn.stroke and session.orientation==C.identity,'disabled PaintRotationEnabled keeps server orientation locked at identity')
Config.Paint.Flip.RotationEnabled = true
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
item.totalArea = item.area / Config.Paint.Brush.Target
local complete = Painting.Apply(session,item,request,pose,origin,.5)
check(complete and complete.complete and item.progress == 1 and item.paintSeconds < 12,'coverage completes without hidden 12 second gate')
item.strokePoints = Config.Paint.Network.StrokePointBudget
request.sequence = 7
local capped = Painting.Apply(session,item,request,pose,origin,.6)
check(capped and not capped.stroke and item.strokePoints == Config.Paint.Network.StrokePointBudget,'visual budget remains bounded independently of coverage')
local combined = C.Angles(.7,-.3,.4)
request.sequence, request.orientation, request.samples = 8, combined, {}
local beforeEmpty = item.area
local empty = Painting.Apply(session,item,request,pose,origin,.7)
check(empty and not empty.stroke and item.area == beforeEmpty,'pose-only batch cannot award coverage')
check(session.orientation == combined,'pose-only batch publishes complete orientation')
request.sequence = 7
request.orientation = C.identity
check(Painting.Apply(session,item,request,pose,origin,.8) == nil and session.orientation == combined,'old batch cannot roll pose back')
local originalTarget = Config.Paint.Brush.Target
item.totalArea = item.area / 0.4
Config.Paint.Brush.Target = 0.8
request.sequence = 9
local partial = Painting.Apply(session,item,request,pose,origin,.9)
check(partial and not partial.complete and math.abs(item.progress-.5)<1e-6,'changing the target changes the completion threshold')
Config.Paint.Brush.Target = originalTarget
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
Config.Paint.Flip.RotationEnabled = false
check(Config.Paint.Brush.Radius > 0 and Config.Paint.Brush.Target > 0 and Config.Paint.Brush.Target <= 1 and Config.Paint.Brush.FlatTarget > 0 and Config.Paint.Brush.FlatTarget <= 1,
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
	check(math.abs(flatItem.progress - math.min(flatItem.area / (flatItem.totalArea * Config.Paint.Brush.FlatTarget), 1)) < 1e-6,
		'flat mode computes progress against Config.Paint.Brush.FlatTarget')

	flatItem.totalArea = flatItem.area / Config.Paint.Brush.FlatTarget
	local doneFlat = Painting.Apply(flatSession, flatItem, {
		sequence = 3,
		orientation = C.identity,
		samples = {},
	}, pose, origin, .3)
	check(doneFlat and doneFlat.complete and flatItem.progress == 1 and not flatItem.paintFlipped,
		'flat non-curved mode completes cleanly without auto-flip')

	flatItem.totalArea = flatItem.area / (Config.Paint.Brush.Target * 0.5)
	Config.Paint.Flip.RotationEnabled = true
	local rotCheck = Painting.Apply(flatSession, flatItem, { sequence = 4, orientation = C.identity, samples = {} }, pose, origin, .4)
	check(rotCheck and not rotCheck.complete and math.abs(flatItem.progress - 0.5) < 1e-6,
		'rotation mode switches threshold back to Config.Paint.Brush.Target')
	Config.Paint.Flip.RotationEnabled = false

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
		totemId = Config.Paint.Rune.Totems.defaultId,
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
	local mask = MaskData.Get(Config.Paint.Rune.Totems.defaultId)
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
	local assistDefs = { { id = 'UpperTorso', count = 20, cells = {} } }
	for index = 1, 20 do assistDefs[1].cells[index] = index end
	local assistMask = { totalCells = 20, partCells = assistDefs }
	local assistCoverage = {}
	for index = 1, 14 do assistCoverage[index] = true end
	check(not Painting.CanSweepFinish(assistMask, assistCoverage, 18, .90, .85),
		'a part below the sweep minimum needs ordinary painting')
	assistCoverage[15] = true
	check(not Painting.CanSweepFinish(assistMask, assistCoverage, 17, .90, .85),
		'sweep requires the same total threshold as automatic completion')
	check(Painting.CanSweepFinish(assistMask, assistCoverage, 18, .90, .85),
		'sweep is available once each part reaches 75 percent and total reaches 90 percent')
	local totem = TotemConfig.Get(totemItem.totemId)
	local previousThreshold = totem.completeThreshold
	totem.completeThreshold = 0.50
	local resInside = Painting.Apply(totemSession, totemItem, { sequence = 1, samples = { hitInside } }, pose, totemOrigin, .1)
	local expectedProgress = (totemItem.totemCoveredCount or 0) / math.floor(mask.totalCells * 0.50)
	check(math.abs(totemItem.progress - expectedProgress) < 1e-6, 'server scoring uses the selected totem threshold')
	check(resInside and (totemItem.totemCoveredCount or 0) > 0 and totemItem.progress > 0 and not totemItem.paintFlipped,
		'curved totem mode scores hits inside totem grid without flipping')

	-- 从 LeftFoot 正面三角面中找一处位于图腾之外的点，验证画在图腾外计数不增加
	local outOfTotem = nil
	local gFoot = Curve.Geometry(totemFoot)
	for _, tri in gFoot.triangles do
		if tri.allowed and tri.normal.Z >= 0.4 then
			local cLocal = (tri.a + tri.b + tri.c) / 3
			local rest = Curve.ToModelRest('LeftFoot', cLocal)
			if not MaskData.HasAnyValidCell(mask, rest.X, rest.Y, Config.Paint.Brush.Radius) then
				local worldPoint = totemFoot.CFrame:PointToWorldSpace(cLocal)
				local hitOrigin = Roblox.Vector3.new(worldPoint.X, worldPoint.Y, 10)
				local cand = Curve.Intersect(totemFoot, totemFoot.CFrame:PointToObjectSpace(hitOrigin), -Roblox.Vector3.zAxis, 20)
				if cand then
					local restCand = Curve.ToModelRest('LeftFoot', Curve.Point(totemFoot, cand))
					if not MaskData.HasAnyValidCell(mask, restCand.X, restCand.Y, Config.Paint.Brush.Radius) then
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
	totem.completeThreshold = previousThreshold

	-- 验证：若总覆盖达标但任一独立部位（例如 RightLowerLeg）未达最低比例，不会提前完成，进度钳制在 0.99
	local threshold = totem.completeThreshold
	local thresholdCount = math.ceil(mask.totalCells * threshold)
	local missingLegCovered = {}
	for _, entry in mask.partCells do
		if entry.id ~= 'RightLowerLeg' then
			for _, idx in entry.cells do
				missingLegCovered[idx] = true
			end
		end
	end
	check(not MaskData.ArePartsCovered(mask, missingLegCovered, totem.partMinCoverage),
		'leaving an entire limb uncovered fails per-part coverage check')
	check(MaskData.ComputeProgress(thresholdCount, mask.totalCells, threshold, mask, missingLegCovered, totem.partMinCoverage) == 0.99,
		'ComputeProgress clamps at 0.99 when total threshold is met but a limb is incomplete')

	-- 用单个图腾的自定义部位阈值准备完成线前一格，确保服务端按当前图腾判定。
	local finalHit = hitInside
	local rest = Curve.ToModelRest('UpperTorso', Curve.Point(totemTorso, finalHit))
	local brushCells = {}
	MaskData.StampCircle(mask, rest.X, rest.Y, Config.Paint.Brush.Radius, brushCells)
	local finalCell = assert(next(brushCells), 'final stroke must cover a valid cell')
	local covered = {}
	local count = 0
	local previousPartMin = totem.partMinCoverage
	totem.partMinCoverage = 0.55
	for _, part in mask.partCells do
		local required = math.ceil(part.count * totem.partMinCoverage)
		for _, idx in part.cells do
			if required == 0 then break end
			if idx ~= finalCell then
				covered[idx] = true
				count += 1
				required -= 1
			end
		end
		assert(required == 0, 'each part must meet its minimum before the final stroke')
	end
	local beforeCompletion = math.floor(mask.totalCells * threshold) - 1
	for _, part in mask.partCells do
		for _, idx in part.cells do
			if count >= beforeCompletion then break end
			if idx ~= finalCell and not covered[idx] then
				covered[idx] = true
				count += 1
			end
		end
	end
	assert(count == beforeCompletion, 'fixture must start one cell below completion')
	assert(not MaskData.ArePartsCovered(mask, covered, previousPartMin), 'fixture distinguishes the configured and original part thresholds')
	totemItem.totemCovered, totemItem.totemCoveredCount = covered, count
	local finalRes = Painting.Apply(totemSession, totemItem, { sequence = 3, samples = { finalHit } }, pose, totemOrigin, .3)
	check(finalRes and finalRes.complete and totemItem.progress == 1 and not totemItem.paintFlipped,
		'curved totem completes using its configured part minimum and fills to 100% without flipping')
	totem.partMinCoverage = previousPartMin

	local function SeedTorsoCoverage(ratio)
		local seeded, hits = {}, 0
		for _, entry in mask.partCells do
			local limit = if entry.id == 'UpperTorso' then math.floor(entry.count * ratio) else entry.count
			for index = 1, limit do
				seeded[entry.cells[index]] = true
				hits += 1
			end
		end
		totemItem.totemCovered, totemItem.totemCoveredCount, totemItem.progress = seeded, hits, .99
		totemSession.assistSamples, totemSession.assistCount, totemSession.assistSweep = nil, nil, nil
		assert(hits >= math.floor(mask.totalCells * threshold) * Config.Paint.Brush.AssistProgress, 'fixture needs to be close to completion')
	end

	SeedTorsoCoverage(.74)
	Painting.UpdateAssist(totemSession, totemItem, totemOrigin)
	check(totemSession.assistSamples and totemSession.assistSamples[1] and not totemSession.assistSweep, 'a visible gap below the sweep minimum is an ordinary paint hint')
	local noSweep = Painting.Apply(totemSession, totemItem, { sequence = 4, samples = {} }, pose, totemOrigin, .4)
	check(noSweep and not noSweep.complete, 'an ordinary hint does not complete the rune')
	SeedTorsoCoverage(.79)
	Painting.UpdateAssist(totemSession, totemItem, totemOrigin)
	local sweepSample = totemSession.assistSamples and totemSession.assistSamples[1]
	check(sweepSample and totemSession.assistSweep, 'an eligible torso gets a target on its visible surface')
	local missedSweep = Painting.Apply(totemSession, totemItem, { sequence = 5, samples = {} }, pose, totemOrigin, .5)
	check(missedSweep and not missedSweep.complete, 'a packet without target contact cannot complete the rune')
	local staleSweep = Painting.Apply(totemSession, totemItem, {
		sequence = 6, samples = { sweepSample }, assistIndex = 1, assistCoverage = totemSession.assistCount - 1,
	}, pose, totemOrigin, .6)
	check(staleSweep and not staleSweep.complete, 'an outdated outline cannot trigger sweep completion')
	SeedTorsoCoverage(.79)
	Painting.UpdateAssist(totemSession, totemItem, totemOrigin)
	local completedSweep = Painting.Apply(totemSession, totemItem, {
		sequence = 7, samples = { sweepSample }, assistIndex = 1, assistCoverage = totemSession.assistCount,
	}, pose, totemOrigin, .7)
	check(completedSweep and completedSweep.complete and totemItem.progress == 1, 'a validated stroke through the target completes the rune')
	totemMesh:Destroy()
end
-- 带头纹的图腾必须通过头部覆盖率门槛，其他图腾继续按原有部位计分。
do
	local MaskData = require('./RuneTotemMaskData')
	local previousDefaultId = Config.Paint.Rune.Totems.defaultId
	Config.Paint.Rune.Totems.defaultId = 'VortexCurse'
	check(TotemConfig.Get(nil).id == 'VortexCurse' and MaskData.Get(nil).id == 'VortexCurse',
		'totem and baked mask use the same configured default')
	Config.Paint.Rune.Totems.defaultId = previousDefaultId
	local totem = TotemConfig.Get('VortexCurse')
	local baseMask = MaskData.Get(totem.id)
	local headCells = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
	local partCellsWithHead = {}
	for _, part in baseMask.partCells do
		table.insert(partCellsWithHead, part)
	end
	local head = { id = 'Head', count = #headCells, cells = headCells }
	table.insert(partCellsWithHead, head)
	local headMask = table.clone(baseMask)
	headMask.totalCells = baseMask.totalCells + #headCells
	headMask.partCells = partCellsWithHead

	local covered, count = {}, 0
	for _, part in baseMask.partCells do
		for _, index in part.cells do
			covered[index] = true
			count += 1
		end
	end
	check(head.count > 0, 'synthetic Head fixture tracks head rune coverage separately')
	local required = math.ceil(head.count * totem.partMinCoverage)
	for i = 1, required - 1 do
		covered[head.cells[i]] = true
		count += 1
	end
	local threshold = totem.completeThreshold
	check(count >= math.floor(headMask.totalCells * threshold), 'head cutoff fixture already satisfies the overall threshold')
	check(MaskData.ComputeProgress(count, headMask.totalCells, threshold, headMask, covered, totem.partMinCoverage) == 0.99,
		'a head one cell short of the per-part threshold blocks completion')
	covered[head.cells[required]] = true
	check(MaskData.ComputeProgress(count + 1, headMask.totalCells, threshold, headMask, covered, totem.partMinCoverage) == 1,
		'meeting the head threshold completes when the other parts and total are covered')
	for _, part in MaskData.Get(Config.Paint.Rune.Totems.defaultId).partCells do
		assert(part.id ~= 'Head', 'DemonCrest has no head rune and requires no head coverage')
	end
end
-- 实机缩放/重叠白膜肢体与 35° 俯拍视角：总覆盖达标但阻挡部位只剩遮挡或边缘格时，UpdateAssist 仍必须给出可见提示点并支持补画/一笔收尾。
do
	local MaskData = require('./RuneTotemMaskData')
	local Data = require('./BodySurfaceData')
	local liveSpecs = {
		Head = { pos = Roblox.Vector3.new(-16.1336002, 5.0000010, 16.5304165), size = Roblox.Vector3.new(1.1589776, 1.1820127, 1.1606383) },
		UpperTorso = { pos = Roblox.Vector3.new(-16.1336002, 5.0, 15.1443892), size = Roblox.Vector3.new(1.6954771, 1.6980317, 0.9387400) },
		LowerTorso = { pos = Roblox.Vector3.new(-16.1336002, 5.0, 14.1443701), size = Roblox.Vector3.new(1.6927004, 0.4006534, 0.9036000) },
		LeftUpperArm = { pos = Roblox.Vector3.new(-17.3336124, 5.0000019, 15.3130808), size = Roblox.Vector3.new(0.6141189, 1.2415985, 0.6146097) },
		LeftLowerArm = { pos = Roblox.Vector3.new(-17.3336086, 5.0000010, 14.7203302), size = Roblox.Vector3.new(0.5152667, 1.1175123, 0.5156785) },
		LeftHand = { pos = Roblox.Vector3.new(-17.3336086, 5.0000010, 14.0943518), size = Roblox.Vector3.new(0.5413467, 0.3157657, 0.6683734) },
		RightUpperArm = { pos = Roblox.Vector3.new(-14.9335909, 5.0, 15.3130808), size = Roblox.Vector3.new(0.6141189, 1.2415985, 0.6146097) },
		RightLowerArm = { pos = Roblox.Vector3.new(-14.9335909, 5.0000005, 14.7203302), size = Roblox.Vector3.new(0.5152667, 1.1175123, 0.5156786) },
		RightHand = { pos = Roblox.Vector3.new(-14.9335909, 5.0000010, 14.0943518), size = Roblox.Vector3.new(0.5413467, 0.3157657, 0.6683733) },
		LeftUpperLeg = { pos = Roblox.Vector3.new(-16.6336040, 5.0000005, 13.5236101), size = Roblox.Vector3.new(0.7432668, 1.3629318, 0.7281880) },
		LeftLowerLeg = { pos = Roblox.Vector3.new(-16.6336040, 5.0000014, 12.7434835), size = Roblox.Vector3.new(0.5833387, 1.3006644, 0.5715623) },
		LeftFoot = { pos = Roblox.Vector3.new(-16.6336021, 5.0000014, 12.0943823), size = Roblox.Vector3.new(0.6961232, 0.3119938, 1.0010667) },
		RightUpperLeg = { pos = Roblox.Vector3.new(-15.6335974, 4.9999533, 13.5236101), size = Roblox.Vector3.new(0.7432667, 1.3629318, 0.7281880) },
		RightLowerLeg = { pos = Roblox.Vector3.new(-15.6335955, 5.0000014, 12.7434835), size = Roblox.Vector3.new(0.5833387, 1.3006644, 0.5715623) },
		RightFoot = { pos = Roblox.Vector3.new(-15.6335955, 5.0000014, 12.0943823), size = Roblox.Vector3.new(0.6961231, 0.3119938, 1.0010667) },
	}
	local liveModel = Roblox.Instance.new('Model')
	liveModel:SetAttribute('SurfaceVersion', Curve.Version)
	local lieRot = C.fromMatrix(Roblox.Vector3.zero, Roblox.Vector3.new(-1, 0, 0), Roblox.Vector3.new(0, 0, 1), Roblox.Vector3.new(0, 1, 0))
	local livePose = {}
	for name, spec in liveSpecs do
		local p = Roblox.Instance.new('Part')
		p.Name, p.Size, p.CFrame = name, spec.size, C.new(spec.pos) * lieRot
		p:SetAttribute('SurfaceVersion', Curve.Version)
		p:SetAttribute('Paintable', true)
		if name == 'UpperTorso' then
			p:SetAttribute('RestPose', C.Angles(0, math.pi, 0))
		end
		p.Parent = liveModel
		livePose[name] = p.CFrame
	end
	local liveCamOrigin = Rotation.CameraPose(Roblox.Vector3.new(-16.1336002, 5.0, 14.9444036), 1).Position
	local liveBodyMesh = Curve.BodyMesh(liveModel)
	local liveSide = Curve.FlatSide(liveModel, false)
	local liveFront = if liveSide == 1 then 1 else -1

	-- 1) AlchemyArray：除 LeftLowerLeg 外全部涂满，LeftLowerLeg 也把所有非遮挡格涂满（只剩被 LeftUpperLeg 遮挡的格）
	local gcCfg = TotemConfig.Get('AlchemyArray')
	local gcMask = MaskData.Get('AlchemyArray')
	local gcCovered, gcCount = {}, 0
	for _, entry in gcMask.partCells do
		if entry.id ~= 'LeftLowerLeg' then
			for _, cell in entry.cells do
				gcCovered[cell] = true
				gcCount += 1
			end
		else
			local legPart = liveModel:FindFirstChild('LeftLowerLeg')
			local offset = Curve.ToModelRest('LeftLowerLeg', Roblox.Vector3.zero)
			local radius = legPart.Size.Z
			local geom = Curve.Geometry(legPart)
			for _, cell in entry.cells do
				local x = gcMask.minX + ((cell % gcMask.gridSize + 0.5) / gcMask.gridSize) * (gcMask.maxX - gcMask.minX)
				local y = gcMask.maxY - ((math.floor(cell / gcMask.gridSize) + 0.5) / gcMask.gridSize) * (gcMask.maxY - gcMask.minY)
				local start = Roblox.Vector3.new(x - offset.X, y - offset.Y, liveFront * radius)
				local s = Curve.Intersect(legPart, start, -liveFront * Roblox.Vector3.zAxis, radius * 2)
				local tri = s and s.triangle and geom.triangles[s.triangle]
				if s and tri and Curve.FlatSideDot(tri.normal, liveSide) >= Curve.FlatCoverageMinDot then
					local pt = legPart.CFrame:PointToWorldSpace(Curve.Point(legPart, s))
					local dir = pt - liveCamOrigin
					local h, d = Curve.FirstHit(liveBodyMesh, liveCamOrigin, dir.Unit, dir.Magnitude + 0.015)
					if h and h.part == 'LeftLowerLeg' and math.abs(d - dir.Magnitude) <= 0.015 then
						gcCovered[cell] = true
						gcCount += 1
					end
				end
			end
		end
	end
	local gcSession = { token = 'gc-live', sequence = 0, last = 0, orientation = C.identity, bodyMesh = liveBodyMesh, bodyMeshModel = liveModel }
	local gcItem = {
		model = liveModel, covered = {}, totemId = 'AlchemyArray',
		totemCovered = gcCovered, totemCoveredCount = gcCount,
		area = 0, totalArea = 100, paintSeconds = 0, progress = 0.99,
		strokes = {}, strokePoints = 0, poseBody = livePose,
	}
	check(MaskData.ComputeProgress(gcCount, gcMask.totalCells, gcCfg.completeThreshold, gcMask, gcCovered, gcCfg.partMinCoverage) == 0.99,
		'AlchemyArray fixture reaches 99% blocked only by occluded LeftLowerLeg cells')

	-- 先验证低于阈值时清空旧提示，且空提示不会被 assistCount 缓存住
	gcSession.assistSamples, gcSession.assistCount, gcSession.assistSweep = { hitInside }, 0, false
	gcItem.totemCoveredCount = 0
	Painting.UpdateAssist(gcSession, gcItem, liveCamOrigin)
	check(gcSession.assistSamples == nil and gcSession.assistCount == nil, 'UpdateAssist clears stale assist below threshold')

	gcItem.totemCoveredCount = gcCount
	gcSession.assistSamples, gcSession.assistCount, gcSession.assistSweep = {}, gcCount, false
	Painting.UpdateAssist(gcSession, gcItem, liveCamOrigin)
	check(gcSession.assistSamples and #gcSession.assistSamples >= 1,
		'UpdateAssist recovers non-empty samples when only occluded LeftLowerLeg cells remain and never caches empty table')

	local legBefore = 0
	for _, entry in gcMask.partCells do
		if entry.id == 'LeftLowerLeg' then
			for _, cell in entry.cells do
				if gcCovered[cell] then legBefore += 1 end
			end
		end
	end
	local chosen = gcSession.assistSamples[1]
	local applyRes = Painting.Apply(gcSession, gcItem, { sequence = 1, samples = { chosen } }, C.identity, liveCamOrigin, 1.0)
	local legAfter = 0
	for _, entry in gcMask.partCells do
		if entry.id == 'LeftLowerLeg' then
			for _, cell in entry.cells do
				if gcCovered[cell] then legAfter += 1 end
			end
		end
	end
	check(applyRes and applyRes.stroke and #applyRes.stroke.samples == 1,
		'recommended occluded-cell sample passes server visibility and normal validation in Painting.Apply')
	check(legAfter > legBefore or gcItem.progress == 1,
		'painting the recommended sample increases LeftLowerLeg coverage or completes the totem')

	-- 2) 遍历全部 8 套图腾：在实机缩放重叠几何下，任一部位只剩遮挡/边缘格时均能产出至少 1 个有效可见提示点
	for _, totemEntry in Config.Paint.Rune.Totems.entries do
		local mask = MaskData.Get(totemEntry.id)
		for _, blockedPart in mask.partCells do
			local coveredMap, cnt = {}, 0
			for _, entry in mask.partCells do
				if entry.id ~= blockedPart.id then
					for _, cell in entry.cells do
						coveredMap[cell] = true
						cnt += 1
					end
				else
					local partObj = liveModel:FindFirstChild(entry.id)
					local offset = Curve.ToModelRest(entry.id, Roblox.Vector3.zero)
					local radius = partObj.Size.Z
					local geom = Curve.Geometry(partObj)
					for _, cell in entry.cells do
						local x = mask.minX + ((cell % mask.gridSize + 0.5) / mask.gridSize) * (mask.maxX - mask.minX)
						local y = mask.maxY - ((math.floor(cell / mask.gridSize) + 0.5) / mask.gridSize) * (mask.maxY - mask.minY)
						local start = Roblox.Vector3.new(x - offset.X, y - offset.Y, liveFront * radius)
						local s = Curve.Intersect(partObj, start, -liveFront * Roblox.Vector3.zAxis, radius * 2)
						local tri = s and s.triangle and geom.triangles[s.triangle]
						if s and tri and Curve.FlatSideDot(tri.normal, liveSide) >= Curve.FlatCoverageMinDot then
							local pt = partObj.CFrame:PointToWorldSpace(Curve.Point(partObj, s))
							local dir = pt - liveCamOrigin
							local h, d = Curve.FirstHit(liveBodyMesh, liveCamOrigin, dir.Unit, dir.Magnitude + 0.015)
							if h and h.part == entry.id and math.abs(d - dir.Magnitude) <= 0.015 then
								coveredMap[cell] = true
								cnt += 1
							end
						end
					end
				end
			end
			if not MaskData.ArePartsCovered(mask, coveredMap, totemEntry.partMinCoverage) then
				local sSession = { token = 's-' .. totemEntry.id, sequence = 0, last = 0, orientation = C.identity, bodyMesh = liveBodyMesh, bodyMeshModel = liveModel }
				local sItem = {
					model = liveModel, covered = {}, totemId = totemEntry.id,
					totemCovered = coveredMap, totemCoveredCount = cnt,
					area = 0, totalArea = 100, paintSeconds = 0, progress = 0.99,
					strokes = {}, strokePoints = 0, poseBody = livePose,
				}
				Painting.UpdateAssist(sSession, sItem, liveCamOrigin)
				check(sSession.assistSamples and #sSession.assistSamples >= 1,
					'UpdateAssist returns non-empty samples for ' .. totemEntry.id .. ' blocked on ' .. blockedPart.id)
			end
		end
	end
	liveModel:Destroy()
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
