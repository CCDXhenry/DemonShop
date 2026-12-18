-- 搬运工具分层槽位布局：按等级计算白膜在肩位、背架或拖车中的非对称凌乱目标位姿与扰动
--!strict
local PhysicsConfig = require(script.Parent.PhysicsConfig)

local CarryLayoutRules = {}

local Stack = PhysicsConfig.CarryStack

local function makeSlot(pos: Vector3, rx: number, ry: number, rz: number): CFrame
	return CFrame.new(pos) * CFrame.Angles(math.rad(rx), math.rad(ry), math.rad(rz))
end

-- Lv.2 搬运背架（3 槽，横向交错平搭于背架后方，头尾交错且微倾让四肢自由垂落）
local FRAME_SLOTS: { CFrame } = {
	CFrame.new(-0.14, -0.28, 0.76) * CFrame.Angles(math.rad(10), math.rad(-14), math.rad(-8)) * PhysicsConfig.ShoulderRotation,
	CFrame.new(0.18, 0.82, 0.70) * CFrame.Angles(math.rad(-12), math.rad(168), math.rad(12)) * PhysicsConfig.ShoulderRotation,
	CFrame.new(-0.16, 1.92, 0.80) * CFrame.Angles(math.rad(14), math.rad(18), math.rad(-14)) * PhysicsConfig.ShoulderRotation,
}

-- Lv.3 带轮小铁篮（8 槽，紧挤歪斜塞入篮内，多朝向斜倚交错露出篮口）
local BASKET_SLOTS: { CFrame } = {
	-- 底层交错斜塞 4 人
	makeSlot(Vector3.new(-0.76, 1.98, -0.58), 24, 34, -26),
	makeSlot(Vector3.new(0.68, 2.02, -0.64), 18, -112, 22),
	makeSlot(Vector3.new(-0.62, 2.04, 0.56), -28, 128, -18),
	makeSlot(Vector3.new(0.74, 1.96, 0.48), -16, -42, 32),
	-- 中上层歪斜叠压 4 人
	makeSlot(Vector3.new(-0.22, 2.26, -0.24), 32, -74, 28),
	makeSlot(Vector3.new(0.46, 2.34, 0.08), -22, 62, -34),
	makeSlot(Vector3.new(-0.56, 2.48, 0.22), 14, 140, 24),
	makeSlot(Vector3.new(0.14, 2.54, 0.66), -32, -14, -20),
}

-- Lv.4 折叠露营拖车（14 槽，6+5+2+1 歪斜交错人山，底层斜倚、中层穿插横躺与侧倾、顶层冒尖）
local WAGON_SLOTS: { CFrame } = {
	-- 第 1 层（6 人，底层歪斜塞满车斗）
	makeSlot(Vector3.new(-0.84, 2.18, -1.18), 22, 28, -24),
	makeSlot(Vector3.new(0.78, 2.22, -1.12), 18, -96, 28),
	makeSlot(Vector3.new(-0.88, 2.24, 0.06), -26, 118, -18),
	makeSlot(Vector3.new(0.86, 2.20, -0.04), 28, -38, 34),
	makeSlot(Vector3.new(-0.74, 2.22, 1.14), -20, 68, -28),
	makeSlot(Vector3.new(0.80, 2.18, 1.22), -24, -138, 20),
	-- 第 2 层（5 人，横躺与大幅斜倾交错）
	makeSlot(Vector3.new(-0.56, 3.38, -0.74), 36, -64, 58),
	makeSlot(Vector3.new(0.62, 3.44, -0.58), -28, 88, -66),
	makeSlot(Vector3.new(-0.60, 3.46, 0.68), 42, 142, 48),
	makeSlot(Vector3.new(0.54, 3.40, 0.80), -34, -28, -74),
	makeSlot(Vector3.new(0.08, 3.58, 0.02), 24, 18, 82),
	-- 第 3 层（2 人，交错搭顶）
	makeSlot(Vector3.new(-0.38, 4.68, -0.18), 32, -108, -54),
	makeSlot(Vector3.new(0.42, 4.76, 0.24), -26, 54, 62),
	-- 第 4 层（顶峰 1 人，歪斜冒尖）
	makeSlot(Vector3.new(-0.08, 5.84, -0.06), 28, -22, -38),
}

-- Lv.5 超市购物车（20 槽，7+6+4+2+1 高耸歪斜人山，各层横斜叠压）
local CART_SLOTS: { CFrame } = {
	-- 第 1 层（7 人，篮底各朝不同方向紧挤）
	makeSlot(Vector3.new(-0.92, 2.84, -1.28), 24, 32, -22),
	makeSlot(Vector3.new(0.88, 2.86, -1.22), 18, -104, 26),
	makeSlot(Vector3.new(-0.98, 2.88, 0.08), -22, 122, -28),
	makeSlot(Vector3.new(0.06, 2.82, -0.26), 30, -18, 34),
	makeSlot(Vector3.new(0.96, 2.88, -0.06), 26, -56, 22),
	makeSlot(Vector3.new(-0.88, 2.84, 1.24), -28, 76, -24),
	makeSlot(Vector3.new(0.90, 2.86, 1.28), -18, -144, 30),
	-- 第 2 层（6 人，侧趴与横叠交错）
	makeSlot(Vector3.new(-0.68, 4.02, -0.88), 38, -72, 62),
	makeSlot(Vector3.new(0.72, 4.06, -0.78), -32, 94, -58),
	makeSlot(Vector3.new(-0.74, 4.08, 0.22), 28, 138, 78),
	makeSlot(Vector3.new(0.70, 4.04, 0.18), -40, -34, -68),
	makeSlot(Vector3.new(-0.58, 4.02, 0.98), 24, 44, -84),
	makeSlot(Vector3.new(0.64, 4.08, 0.94), -26, -118, 52),
	-- 第 3 层（4 人，斜倚交叉堆高）
	makeSlot(Vector3.new(-0.48, 5.22, -0.44), 34, -88, 48),
	makeSlot(Vector3.new(0.46, 5.26, -0.36), -30, 62, -64),
	makeSlot(Vector3.new(-0.42, 5.28, 0.48), 26, 152, -46),
	makeSlot(Vector3.new(0.48, 5.24, 0.44), -36, -16, 72),
	-- 第 4 层（2 人，歪斜卡位）
	makeSlot(Vector3.new(-0.30, 6.38, -0.14), 32, -124, -56),
	makeSlot(Vector3.new(0.32, 6.44, 0.16), -28, 42, 52),
	-- 第 5 层（顶峰 1 人，歪斜俯仰）
	makeSlot(Vector3.new(0.06, 7.45, -0.04), 26, -34, 36),
}

local LEVEL_SLOTS: { [number]: { CFrame } } = {
	[2] = FRAME_SLOTS,
	[3] = BASKET_SLOTS,
	[4] = WAGON_SLOTS,
	[5] = CART_SLOTS,
}

local function shoulderStackOffset(scale: Vector3, layer: number): CFrame
	if layer == 0 then
		return CFrame.new(PhysicsConfig.ShoulderOffset * scale) * PhysicsConfig.ShoulderRotation
	end
	local height = Stack.SecondGap
	if layer >= 2 then
		height += Stack.ThirdGap + Stack.NextGap * (1 - Stack.GapDecay ^ (layer - 2)) / (1 - Stack.GapDecay)
	end
	local side = if layer % 2 == 1 then 1 else -1
	local stagger = Vector3.new(side * Stack.SideOffset, height, math.min(Stack.BackStep * layer, Stack.BackLimit))
	return CFrame.new((PhysicsConfig.ShoulderOffset + stagger) * scale)
		* CFrame.Angles(0, side * Stack.Yaw, 0) * PhysicsConfig.ShoulderRotation
end

function CarryLayoutRules.SlotOffset(carryLevel: number, layer: number, scale: Vector3): CFrame
	if carryLevel <= 1 then
		return shoulderStackOffset(scale, layer)
	end
	local slots = LEVEL_SLOTS[carryLevel] or CART_SLOTS
	local index = layer + 1
	local preset = slots[index]
	if preset then
		return preset
	end
	local extra = index - #slots
	local top = slots[#slots]
	local side = if extra % 2 == 1 then 1 else -1
	return CFrame.new(top.Position + Vector3.new(side * 0.25, 1.05 * extra, 0)) * top.Rotation
end

function CarryLayoutRules.JitterOffset(
	carryLevel: number,
	layer: number,
	r1: number,
	r2: number,
	r3: number,
	r4: number,
	r5: number,
	r6: number
): CFrame
	if carryLevel <= 1 then
		return CFrame.new(r1 * 0.05, r2 * 0.04, r3 * 0.05)
			* CFrame.Angles(math.rad(r4 * 6), math.rad(r5 * 8), math.rad(r6 * 6))
	elseif carryLevel == 2 then
		return CFrame.new(r1 * 0.12, r2 * 0.06, r3 * 0.08)
			* CFrame.Angles(math.rad(r4 * 10), math.rad(r5 * 14), math.rad(r6 * 10))
	end
	local layerScale = math.max(0.55, 1 - math.max(0, layer) * 0.03)
	return CFrame.new(r1 * 0.20 * layerScale, r2 * 0.09, r3 * 0.20 * layerScale)
		* CFrame.Angles(math.rad(r4 * 16), math.rad(r5 * 28), math.rad(r6 * 16))
end

-- 支撑点以胸腔为基准。过渡按服务器时间求值，迟到快照直接追到当前进度。
function CarryLayoutRules.Torso(slot: {offset: CFrame, from: CFrame, started: number, duration: number, drop: Vector3?, lift: boolean}, support: CFrame, now: number): CFrame
	local target = support * slot.offset
	local t = math.clamp((now - slot.started) / math.max(slot.duration, 0.001), 0, 1)
	local drop = slot.drop
	if drop then
		target = CFrame.new(drop) * CFrame.Angles(math.pi / 2, 0, 0)
	elseif t >= 1 then
		return target
	end
	local alpha = t*t*(3-2*t)
	local arc = if drop then 1.1 elseif slot.lift then 1 else 0
	return slot.from:Lerp(target, alpha) + Vector3.yAxis * (4*alpha*(1-alpha)*arc)
end

return CarryLayoutRules
