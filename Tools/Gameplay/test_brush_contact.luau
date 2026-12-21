-- 生产画笔姿态回归：模拟模型枢轴与笔尖附件，核对可见光斑和落墨中心。
local R = require('@lune/roblox')
local Brush = require('./PaintBrush3DView')
local Config = require('./GameConfig')
local V, C = R.Vector3, R.CFrame

for _, fps in { 15, 30, 60, 120 } do
	local brush = Brush.new('TestBrush', { pulseSeconds = 0.2, pulseIntensity = 1 })
	local pivot = C.identity
	brush.model = {
		GetAttribute = function() return nil end,
		PivotTo = function(_, value) pivot = value end,
	}
	brush.tipLocalOffset = C.new(0.2, -1, 0.1) * C.Angles(0, 0, 0.5)
	brush.tipBillboard = {}
	brush:SetLocalState(V.zero, V.yAxis, false, true, V.xAxis, V.yAxis, true)
	brush:Step(1 / fps)
	for _, y in { 1, 0.4, -0.7, -1, -1, 0.5 } do
		local hit = V.new(0.45, y, 0.3)
		brush:SetLocalState(hit, V.zAxis, true, true, V.xAxis, V.yAxis, true)
		brush:TriggerGlow()
		brush:Step(1 / fps)
		assert(((pivot * brush.tipLocalOffset).Position - hit).Magnitude < 1e-5, 'visible tip lagged at ' .. fps)
		assert(math.abs(brush.tipBillboard.Size.X.Scale - Config.Paint.Brush.Radius * 2) < 1e-5, 'glow grew outside the footprint')
	end
end
print('PASS: brush contact and glow at 15, 30, 60 and 120 simulated FPS')
