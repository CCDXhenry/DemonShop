-- 曲面图腾圆点端到端回归：正式渲染器生成量化圆点序列，经上传队列和服务端规则保存后重建与接手
local Roblox = require('@lune/roblox')
local View = require('./PaintView')
local Curve = require('./CurvedSurface')
local Data = require('./BodySurfaceData')
local Config = require('./GameConfig')
local Rules = require('./VisualRules')
local Protocol = require('./VisualProtocol')
local Upload = require('./VisualUpload')
local Net = require('./VisualNet')
local count = 0
local function check(value, message) assert(value, message); count += 1 end

local model = Roblox.Instance.new('Model')
model:SetAttribute('SurfaceVersion', Curve.Version)
local part = Roblox.Instance.new('Part')
part.Name, part.Size = 'UpperTorso', Data.Parts.UpperTorso.size
part:SetAttribute('Paintable', true)
part:SetAttribute('SurfaceVersion', Curve.Version)
part.Parent = model
local lowerTorso = Roblox.Instance.new('Part')
lowerTorso.Name, lowerTorso.Size = 'LowerTorso', Data.Parts.LowerTorso.size
lowerTorso:SetAttribute('Paintable', true)
lowerTorso:SetAttribute('SurfaceVersion', Curve.Version)
lowerTorso.Parent = model
local leftUpperLeg = Roblox.Instance.new('Part')
leftUpperLeg.Name, leftUpperLeg.Size = 'LeftUpperLeg', Data.Parts.LeftUpperLeg.size
leftUpperLeg:SetAttribute('Paintable', true)
leftUpperLeg:SetAttribute('SurfaceVersion', Curve.Version)
leftUpperLeg.Parent = model
local head = Roblox.Instance.new('Part')
head.Name, head.Size = 'Head', Data.Parts.Head.size
head:SetAttribute('Paintable', true)
head:SetAttribute('SurfaceVersion', Curve.Version)
head.Parent = model

local bodyId = '1314d4e7-f70a-4f54-a2d9-d0e1612bf7ec'
local session = '7d1516b7-104c-4ab3-91ba-a17d51bb7bd4'
local view = View.new()
view:SetTotem(bodyId, Config.Paint.Rune.Totems.defaultId)
view:Bind(bodyId, model)

-- 沿躯干正面横拖约 0.80 stud：生成量化 Dot 增量片段并经 VisualProtocol 校验证明可同步
local path = {}
for i = 0, 8 do
	local x = -0.4 + i * 0.1
	table.insert(path, Curve.ProjectLocal(part, Roblox.Vector3.new(x, 0.05, part.Size.Z * 0.5)))
end
local newlyCore = view:DrawLocal(bodyId, session, 1, path)
check(newlyCore > 0, 'DrawLocal inside totem activates pixels with stub/real renderer')
local dirty = view:Drain(bodyId)
local state = Rules.New()
table.clear(Net.requests)
local upload = Upload.new()
upload:Begin(session)
upload:Update(dirty, 0.1, 10, false)
check(#Net.requests == 1, 'first curved totem drag produces one upload')
local request = Net.requests[1]
check(Protocol.Validate(request), 'generated Dot packet passes wire validation')
local accepted, reason = Rules.Apply(state, request.segments, session)
check(accepted ~= nil and #accepted >= 1, 'curved totem Dot segments accepted: ' .. tostring(reason))

for _, segment in accepted do
	check(string.sub(segment.key, 1, #session + 1) == session .. ':', 'session owns generated Dot key')
	check(segment.surfaceVersion == Curve.Version and segment.mode == 'Dot' and segment.triangle == nil, 'Dot protocol retains quantized rest coords without triangle overhead')
	check(segment.dotX ~= nil and segment.dotY ~= nil and segment.dotRadius ~= nil, 'Dot coordinates present')
end

upload:Ack(request.sequence)
upload.closing = true
upload:Update({}, 0.2, 10, true)
check(Net.requests[2].action == 'EndPaint' and Net.requests[2].sequence == 1, 'intentional exit waits for stored Dot acknowledgement')

local observer = View.new()
observer:Bind(bodyId, model)
observer:Apply(bodyId, accepted)
check(observer.counts[bodyId] == state.count, 'observer rebuild restores all saved Dot records')
local replacement = model:Clone()
observer:Bind(bodyId, replacement)
check(observer.counts[bodyId] == state.count, 'reenter/rebind keeps canonical Dot history')
observer:Apply(bodyId, accepted)
check(observer.counts[bodyId] == state.count, 'sync replay does not duplicate Dot records')

-- 换人接手可继续追加图腾笔迹，原会话被拒
local secondSession = '8796426c-7ee0-4ea8-a0cf-2f29eaf840b4'
local nextHit = Curve.ProjectLocal(part, Roblox.Vector3.new(0, 0.2, part.Size.Z * 0.5))
view:DrawLocal(bodyId, secondSession, 1, { nextHit })
local nextBatch = {}
for _, segment in view:Drain(bodyId) do table.insert(nextBatch, segment) end
check(#nextBatch == 1, 'new session click generates one Dot')
check(Rules.Apply(state, nextBatch, secondSession) ~= nil, 'new painting session can append to existing body')
check(Rules.Apply(state, nextBatch, session) == nil, 'foreign session remains rejected')

-- 验证画在远离图腾的位置（Head 正面）时不产生新 Dot 上传、不触发特效
local outsideHit = Curve.ProjectLocal(head, Roblox.Vector3.new(0, 0, head.Size.Z * 0.5))
local offCount = view:DrawLocal(bodyId, secondSession, 2, { outsideHit })
check(offCount == 0 and next(view:Drain(bodyId)) == nil, 'stroking outside totem produces zero Dot segments')

-- 跨衣裤交界（UpperTorso -> LowerTorso -> LeftUpperLeg）连续拖动不断档
do
	local seamView = View.new()
	local seamBody = 'cross-seam-body'
	local seamSess = '11111111-2222-3333-4444-555555555555'
	seamView:SetTotem(seamBody, Config.Paint.Rune.Totems.defaultId)
	seamView:Bind(seamBody, model)
	local waistPath = {}
	local function addRestPoint(candPart, worldInTorso)
		local offset = Data.Parts[candPart.Name].restOffset
		table.insert(waistPath, Curve.ProjectLocal(candPart, worldInTorso - offset))
	end
	for i = 0, 14 do
		local y = -0.35 - i * 0.095
		local p = Roblox.Vector3.new(0.43, y, 0.48)
		local target = if y >= -0.79 then part elseif y >= -1.21 then lowerTorso else leftUpperLeg
		addRestPoint(target, p)
	end
	seamView:DrawLocal(seamBody, seamSess, 1, waistPath)
	local waistDirty = seamView:Drain(seamBody)
	local partsHit = {}
	local totalWaistDots = 0
	for _, seg in waistDirty do
		partsHit[seg.part] = (partsHit[seg.part] or 0) + 1
		totalWaistDots += 1
	end
	check((partsHit.UpperTorso or 0) >= 1 and (partsHit.LowerTorso or 0) >= 1 and (partsHit.LeftUpperLeg or 0) >= 1,
		string.format('continuous drag across shirt-pants seam hits all 3 parts (Upper=%d, Lower=%d, Leg=%d)', partsHit.UpperTorso or 0, partsHit.LowerTorso or 0, partsHit.LeftUpperLeg or 0))
	check(totalWaistDots >= 4, 'continuous drag across waist emits >=4 Dot segments (' .. totalWaistDots .. ')')
	seamView:Destroy()

	-- 模拟两次独立接触被合并在一个网络批次中，展开图上不应多出桥接点。
	local jumpView = View.new()
	jumpView:SetTotem(seamBody, Config.Paint.Rune.Totems.defaultId)
	jumpView:Bind(seamBody, model)
	jumpView:DrawLocal(seamBody, seamSess, 2, { waistPath[9], waistPath[14] })
	local dots = 0
	for _, seg in jumpView:Drain(seamBody) do
		dots += 1
		check(seg.dotRadius == Config.Paint.Brush.Radius, 'leg dot matches visible tip radius')
	end
	check(dots == 2, 'two separated leg contacts do not paint the strip between them')
	jumpView:Destroy()
end

view:Destroy(); observer:Destroy(); model:Destroy(); replacement:Destroy()
print('PASS: ' .. count .. ' curved totem Dot pipeline assertions (production renderer, queue, protocol and server storage; GPU boundary mocked)')
