-- 正式加工请求入口回归：拒绝请求不广播，合法姿态与完成通知保持有效
local C = require('@lune/roblox').CFrame
local turn = C.Angles(.1,.2,.3)
local M = require('./PaintRequestManager')
local B = require('./PaintRequestBoundary')
local Config = require('./GameConfig')
local checks = 0
local function check(value, message) assert(value, message); checks += 1 end
local player = { GetAttribute = function() return nil end }
local session = {player = player, id = 'body', token = 'session', sequence = 0, last = B.now, orientation = C.identity}
local item = {
	stage = 'Painting', model = {PivotTo = function() end}, covered = {}, area = 0,
	totalArea = 100, paintSeconds = 0, progress = 0, strokes = {}, strokePoints = 0,
}
local manager = setmetatable({
	players = {[player] = {}}, data = {IsActive = function() return true end},
	paint = session, items = {body = item}, Root = function() return {} end,
}, M)
local function send(sequence, token)
	manager:OnRequest(player, {action = 'Paint', session = token or session.token, sequence = sequence, samples = {}, orientation = turn})
end
for sequence = 1, 1000 do send(sequence) end
check(#B.broadcasts == 0, '1000 too-fast requests must produce no broadcasts')
check(session.last == 100 and item.progress == 0, 'rejected requests must not update coverage')
B.now += Config.Paint.Network.BatchInterval
send(1000)
check(#B.broadcasts == 1 and B.broadcasts[1].orientation == C.identity, 'disabled PaintRotationEnabled broadcasts locked identity orientation')
table.clear(B.broadcasts)
Config.Paint.Flip.RotationEnabled = true
B.now += Config.Paint.Network.BatchInterval
send(1001)
check(#B.broadcasts == 1 and B.broadcasts[1].kind == 'PaintPose', 'accepted empty samples still broadcast pose')
check(B.broadcasts[1].orientation == turn, 'accepted pose publishes the new painting angle')
B.now += Config.Paint.Network.BatchInterval
send(1001)
check(#B.broadcasts == 1, 'duplicate sequence must not broadcast even after interval')
send(1002, 'wrong-session')
check(#B.broadcasts == 1 and session.sequence == 1001, 'wrong session is ignored')
item.area = item.totalArea * Config.Paint.Brush.Target
send(1002)
check(#B.broadcasts == 2, 'accepted completion broadcasts final pose')
check(session.finishing and #B.notices == 1 and B.notices[1].notice.kind == 'FinishPaint', 'completion still notifies painter once')
send(1003)
check(#B.broadcasts == 2 and #B.notices == 1, 'finishing session ignores later requests')

local continued
manager.EndPaint = function(_, _, allowContinuation) continued = allowContinuation end
manager.Tell = function() end
manager.Changed = function() end
session.visualSequence = 2
manager:OnRequest(player, {action = 'EndPaint', session = session.token, sequence = 1, continuePaint = true})
check(continued == nil, 'continuation waits for the final visual acknowledgement')
manager:OnRequest(player, {action = 'EndPaint', session = session.token, sequence = 2, continuePaint = true})
check(continued == true, 'a completed visual upload allows the server to continue painting')
manager:OnRequest(player, {action = 'EndPaint', session = session.token, sequence = 2})
check(continued == false, 'ordinary exit does not request another batch')

session.finishing, session.readyAt = false, B.now + 1
B.now += Config.Paint.Network.BatchInterval
send(1004)
check(#B.broadcasts == 2 and session.sequence == 1002, 'a body inbound from the pool cannot be painted before arrival')
item.totemId = 'WatcherMark'
B.now += 1
manager:OnRequest(player, {action = 'PaintBrush', session = session.token, brushVisible = true, brushPressed = false, totemId = 'BloodOath'})
local brushNotice = B.broadcasts[#B.broadcasts]
check(brushNotice.kind == 'PaintBrush' and brushNotice.totemId == 'WatcherMark',
	'brush broadcasts carry the server-assigned totem instead of a client-supplied ID')
Config.Paint.Flip.RotationEnabled = false
print('PASS: '..checks..' production paint request assertions (clock/scene/network boundaries mocked)')
