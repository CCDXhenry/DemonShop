-- 持续图腾圆点输入压力回归：真实时钟测量正式曲面图腾着色器帧延迟
local R = require('@lune/roblox')
local Process = require('@lune/process')
local View = require('./CurvedPaintView')
local Curve = require('./CurvedSurface')
local Data = require('./BodySurfaceData')
local Config = require('./GameConfig')
local B = require('./CurvedRasterBoundary')

local part = R.Instance.new('Part')
part.Name, part.Size = 'UpperTorso', Data.Parts.UpperTorso.size
part:SetAttribute('Paintable', true)
part:SetAttribute('SurfaceVersion', Curve.Version)

-- 在胸部图腾覆盖区生成循环圆点路径样本
local dotPoints = {}
local spacing = math.max(0.05, Config.Paint.Brush.Radius * 0.45)
local previous = R.Vector2.new(0, 0.5)
local remaining = 0
for index = 1, 1024 do
	local phase = index / 1024 * math.pi * 2
	local point = R.Vector2.new(math.sin(phase) * 0.65, math.cos(phase * 2) * 0.65)
	local distance = (point - previous).Magnitude
	while remaining <= distance do
		local p = previous:Lerp(point, if distance > 0 then remaining / distance else 0)
		table.insert(dotPoints, p)
		remaining += spacing
	end
	remaining -= distance
	previous = point
end

local function dotSegment(serial, pt, gesture)
	return {
		key = 'stream:' .. serial,
		version = 1,
		gesture = gesture,
		part = part.Name,
		face = 1,
		u = 0.5,
		v = 0.5,
		glyph = 1,
		angle = 0,
		scale = 1,
		surfaceVersion = Curve.Version,
		mode = 'Dot',
		dotX = pt.X,
		dotY = pt.Y,
		dotRadius = Config.Paint.Brush.Radius,
		totemId = Config.Paint.Rune.Totems.defaultId,
	}
end

local count = 0
for _, fps in { 30, 60 } do
	for _, pixels in { 100, 300 } do
		if Process.args[1] and (fps ~= tonumber(Process.args[1]) or pixels ~= tonumber(Process.args[2])) then
			continue
		end
		local records = {}
		local view = View.new()
		view.diagnostics = { submitted = 0, completed = 0, scanned = 0, commits = 0, commitSeconds = 0 }
		view:SetTotem('body', Config.Paint.Rune.Totems.defaultId)
		view:Bind('body', B.Model({ part }), records)
		B.os.clock = os.clock
		view:Update('body')
		local serial, cursor, oldest, maxPending, maxWait, updateSeconds = 0, 0, 1, 0, 0, 0
		local submittedAt, waits = {}, {}
		local frameCount = fps * 10
		local maxUpdate = 0
		local carryStuds = 0
		for frame = 1, frameCount do
			carryStuds += pixels / 160
			local gesture = math.floor(frame / (fps * 2)) + 1
			while carryStuds >= spacing do
				carryStuds -= spacing
				cursor += 1
				serial += 1
				local s = dotSegment(serial, dotPoints[(cursor - 1) % #dotPoints + 1], gesture)
				records[s.key] = s
				view:Apply('body', s)
				submittedAt[serial] = frame
			end
			local before = os.clock()
			view:Update('body')
			local duration = os.clock() - before
			updateSeconds += duration
			maxUpdate = math.max(maxUpdate, duration)
			local completed = view.diagnostics.completed
			while oldest <= completed do
				table.insert(waits, frame - submittedAt[oldest])
				oldest += 1
			end
			local pending = serial - completed
			maxPending = math.max(maxPending, pending)
			if pending > 0 then
				maxWait = math.max(maxWait, frame - submittedAt[oldest])
			end
		end
		local tail = 0
		while not view:IsReady('body') and tail < 600 do
			view:Update('body')
			tail += 1
		end
		table.sort(waits)
		local p95 = waits[math.max(1, math.ceil(#waits * 0.95))] or frameCount
		local d = view.diagnostics
		print(string.format('STREAM totem-dots %dfps %dpx/frame: input=%d peakPending=%d oldest=%dframes completedP95=%dframes tail=%d ready=%s updateCPU=%.3fs maxUpdate=%.4fs scanned=%d commitCPU=%.4fs',
			fps, pixels, serial, maxPending, maxWait, p95, tail, tostring(view:IsReady('body')), updateSeconds, maxUpdate, d.scanned, d.commitSeconds))
		assert(view:IsReady('body') and d.completed == serial, 'every submitted dot must finish without loss')
		assert(p95 <= 2 and tail <= 2, 'sustained Lune dot input exceeded two-frame latency target')
		count += 2
		view:Destroy()
		table.clear(B.images)
	end
end
part:Destroy()
print('PASS: ' .. count .. ' sustained curved totem dot raster assertions (Lune CPU and mocked image writes; not Studio FPS)')
