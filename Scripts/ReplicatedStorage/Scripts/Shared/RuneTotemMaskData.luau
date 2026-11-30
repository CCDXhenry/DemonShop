-- 预制符文图腾服务端 96×96 权威校验位图与纯规则查表模块（由 bake_rune_totem.py 离线生成）
--!strict
export type PartCells = {
	id: string,
	count: number,
	cells: { number },
}

export type TotemMask = {
	id: string,
	gridSize: number,
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	chestX: number,
	chestY: number,
	maxRadius: number,
	totalCells: number,
	bits: buffer,
	partCells: { PartCells },
}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DECODE_MAP: { [number]: number } = {}
for i = 1, #ALPHABET do
	DECODE_MAP[string.byte(ALPHABET, i)] = i - 1
end

local function DecodeBase64(text: string, expectedBytes: number): buffer
	local out = buffer.create(expectedBytes)
	local write = 0
	local length = #text
	local i = 1
	while i <= length and write < expectedBytes do
		local c1 = DECODE_MAP[string.byte(text, i)] or 0
		local c2 = DECODE_MAP[string.byte(text, i + 1)] or 0
		local b3 = string.byte(text, i + 2)
		local b4 = string.byte(text, i + 3)
		local c3 = if b3 then DECODE_MAP[b3] else nil
		local c4 = if b4 then DECODE_MAP[b4] else nil
		local n = bit32.bor(bit32.lshift(c1, 18), bit32.lshift(c2, 12), bit32.lshift(c3 or 0, 6), c4 or 0)
		buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 16), 255))
		write += 1
		if c3 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 8), 255))
			write += 1
		end
		if c4 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(n, 255))
			write += 1
		end
		i += 4
	end
	return out
end

local GRID_SIZE = 96
local EXPECTED_BYTES = (GRID_SIZE * GRID_SIZE) // 8

local MASKS: { [string]: TotemMask } = {
	["DemonEye_01"] = {
		id = "DemonEye_01",
		gridSize = GRID_SIZE,
		minX = -2.679624,
		maxX = 2.679624,
		minY = -3.352837,
		maxY = 2.006411,
		chestX = 0.000000,
		chestY = 0.050000,
		maxRadius = 3.365522,
		totalCells = 771,
		bits = DecodeBase64("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAQAAAAAAAAAAAADAAwAAAAAAAAAAOIDjxwEcAAAAAAAAPIDv9wE8AAAAAAAAOAD//wAcAAAAAAAAPAD+fwA8AAAAAAAAPBD+fwg8AAAAAAAAPrD//w18AAAAAAAAPvj//x98AAAAAAAAPvj//x98AAAAAAAAHvz//z94AAAAAAAAHPj//x84AAAAAAAADvj//x9wAAAAAAAAHjD//wx4AAAAAAAADDD8PwwwAAAAAAAAAADwDwAAAAAAAAAAAQAP8ACAAAAAAACAAwD//wDAAQAAAADAAwD8PwDAAwAAAADABwD4HwDgAwAAAADAAwDgBwDAAwAAAADAAwDAAwDAAwAAAADgAwAAAADABwAAAACAAwAAAADAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAQAAAAAAAAAAAODv/wcAAAAAAAAAAPD//w8AAAAAAAAAAOD//wcAAAAAAAAAAMDP8wMAAAAAAAAAAACAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIADwAEAAAAAAAAAAOAH4AcAAAAAAAAAAOAP8AcAAAAAAAAAAMAH4AMAAAAAAAAAAOAH4AcAAAAAAAAAAOAH4AcAAAAAAAAAAOAH4AcAAAAAAAAAAMADwAMAAAAAAAAAAMADwAMAAAAAAAAAAIABgAEAAAAAAAAAAIABgAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAOAH4AcAAAAAAAAAAOAH4AcAAAAAAAAAAOAH4AcAAAAAAAAAAOAH4AcAAAAAAAAAAOADwAcAAAAAAAAAAMADwAMAAAAAAAAAAMABgAMAAAAAAAAAAOADwAcAAAAAAAAAAOADwAcAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA", EXPECTED_BYTES),
		partCells = {
			{ id = "LeftLowerArm", count = 29, cells = { 4007, 4102, 4103, 4104, 4198, 4199, 4200, 4201, 4293, 4294, 4295, 4296, 4297, 4390, 4391, 4392, 4393, 4486, 4487, 4488, 4489, 4582, 4583, 4584, 4585, 4586, 4678, 4679, 4680 } },
			{ id = "LeftLowerLeg", count = 46, cells = { 7253, 7254, 7255, 7256, 7257, 7258, 7349, 7350, 7351, 7352, 7353, 7354, 7445, 7446, 7447, 7448, 7449, 7450, 7541, 7542, 7543, 7544, 7545, 7546, 7638, 7639, 7640, 7641, 7642, 7734, 7735, 7736, 7737, 7831, 7832, 7833, 7926, 7927, 7928, 7929, 7930, 8022, 8023, 8024, 8025, 8026 } },
			{ id = "LeftUpperArm", count = 49, cells = { 2658, 2659, 2660, 2754, 2755, 2756, 2757, 2850, 2851, 2852, 2946, 2947, 2948, 2949, 3042, 3043, 3044, 3045, 3138, 3139, 3140, 3141, 3142, 3234, 3235, 3236, 3237, 3238, 3330, 3331, 3332, 3333, 3334, 3427, 3428, 3429, 3430, 3523, 3524, 3525, 3620, 3621, 3622, 3715, 3716, 3717, 3718, 3812, 3813 } },
			{ id = "LeftUpperLeg", count = 51, cells = { 5718, 5719, 5720, 5813, 5814, 5815, 5816, 5817, 5818, 5908, 5909, 5910, 5911, 5912, 5913, 5914, 6005, 6006, 6007, 6008, 6009, 6101, 6102, 6103, 6104, 6105, 6106, 6197, 6198, 6199, 6200, 6201, 6202, 6293, 6294, 6295, 6296, 6297, 6298, 6390, 6391, 6392, 6393, 6486, 6487, 6488, 6489, 6583, 6584, 6679, 6680 } },
			{ id = "LowerTorso", count = 87, cells = { 4943, 4944, 5029, 5030, 5031, 5032, 5033, 5034, 5035, 5037, 5038, 5039, 5040, 5041, 5042, 5043, 5044, 5045, 5046, 5047, 5048, 5049, 5050, 5124, 5125, 5126, 5127, 5128, 5129, 5130, 5131, 5132, 5133, 5134, 5135, 5136, 5137, 5138, 5139, 5140, 5141, 5142, 5143, 5144, 5145, 5146, 5147, 5221, 5222, 5223, 5224, 5225, 5226, 5227, 5228, 5229, 5230, 5231, 5232, 5233, 5234, 5235, 5236, 5237, 5238, 5239, 5240, 5241, 5242, 5318, 5319, 5320, 5321, 5322, 5323, 5326, 5327, 5328, 5329, 5332, 5333, 5334, 5335, 5336, 5337, 5423, 5424 } },
			{ id = "RightLowerArm", count = 29, cells = { 3960, 4055, 4056, 4057, 4150, 4151, 4152, 4153, 4246, 4247, 4248, 4249, 4250, 4342, 4343, 4344, 4345, 4438, 4439, 4440, 4441, 4533, 4534, 4535, 4536, 4537, 4631, 4632, 4633 } },
			{ id = "RightLowerLeg", count = 46, cells = { 7237, 7238, 7239, 7240, 7241, 7242, 7333, 7334, 7335, 7336, 7337, 7338, 7429, 7430, 7431, 7432, 7433, 7434, 7525, 7526, 7527, 7528, 7529, 7530, 7621, 7622, 7623, 7624, 7625, 7718, 7719, 7720, 7721, 7814, 7815, 7816, 7909, 7910, 7911, 7912, 7913, 8005, 8006, 8007, 8008, 8009 } },
			{ id = "RightUpperArm", count = 49, cells = { 2619, 2620, 2621, 2714, 2715, 2716, 2717, 2811, 2812, 2813, 2906, 2907, 2908, 2909, 3002, 3003, 3004, 3005, 3097, 3098, 3099, 3100, 3101, 3193, 3194, 3195, 3196, 3197, 3289, 3290, 3291, 3292, 3293, 3385, 3386, 3387, 3388, 3482, 3483, 3484, 3577, 3578, 3579, 3673, 3674, 3675, 3676, 3770, 3771 } },
			{ id = "RightUpperLeg", count = 51, cells = { 5703, 5704, 5705, 5797, 5798, 5799, 5800, 5801, 5802, 5893, 5894, 5895, 5896, 5897, 5898, 5899, 5990, 5991, 5992, 5993, 5994, 6085, 6086, 6087, 6088, 6089, 6090, 6181, 6182, 6183, 6184, 6185, 6186, 6277, 6278, 6279, 6280, 6281, 6282, 6374, 6375, 6376, 6377, 6470, 6471, 6472, 6473, 6567, 6568, 6663, 6664 } },
			{ id = "UpperTorso", count = 334, cells = { 2447, 2448, 2542, 2543, 2544, 2545, 2631, 2632, 2633, 2637, 2638, 2639, 2640, 2641, 2642, 2646, 2647, 2648, 2727, 2728, 2729, 2730, 2731, 2733, 2734, 2735, 2736, 2737, 2738, 2740, 2741, 2742, 2743, 2744, 2824, 2825, 2826, 2827, 2828, 2829, 2830, 2831, 2832, 2833, 2834, 2835, 2836, 2837, 2838, 2839, 2921, 2922, 2923, 2924, 2925, 2926, 2927, 2928, 2929, 2930, 2931, 2932, 2933, 2934, 3012, 3017, 3018, 3019, 3020, 3021, 3022, 3023, 3024, 3025, 3026, 3027, 3028, 3029, 3030, 3035, 3108, 3109, 3111, 3112, 3113, 3114, 3115, 3116, 3117, 3118, 3119, 3120, 3121, 3122, 3123, 3124, 3125, 3126, 3127, 3128, 3130, 3131, 3203, 3204, 3205, 3206, 3207, 3208, 3209, 3210, 3211, 3212, 3213, 3214, 3215, 3216, 3217, 3218, 3219, 3220, 3221, 3222, 3223, 3224, 3225, 3226, 3227, 3228, 3299, 3300, 3301, 3302, 3303, 3304, 3305, 3306, 3307, 3308, 3309, 3310, 3311, 3312, 3313, 3314, 3315, 3316, 3317, 3318, 3319, 3320, 3321, 3322, 3323, 3324, 3394, 3395, 3396, 3397, 3398, 3399, 3400, 3401, 3402, 3403, 3404, 3405, 3406, 3407, 3408, 3409, 3410, 3411, 3412, 3413, 3414, 3415, 3416, 3417, 3418, 3419, 3420, 3421, 3491, 3492, 3493, 3494, 3495, 3496, 3497, 3498, 3499, 3500, 3501, 3502, 3503, 3504, 3505, 3506, 3507, 3508, 3509, 3510, 3511, 3512, 3513, 3514, 3515, 3516, 3587, 3588, 3589, 3590, 3591, 3592, 3593, 3594, 3595, 3596, 3597, 3598, 3599, 3600, 3601, 3602, 3603, 3604, 3605, 3606, 3607, 3608, 3609, 3610, 3611, 3612, 3684, 3685, 3688, 3689, 3690, 3691, 3692, 3693, 3694, 3695, 3696, 3697, 3698, 3699, 3700, 3701, 3702, 3703, 3706, 3707, 3780, 3781, 3786, 3787, 3788, 3789, 3790, 3791, 3792, 3793, 3794, 3795, 3796, 3797, 3802, 3803, 3884, 3885, 3886, 3887, 3888, 3889, 3890, 3891, 3976, 3977, 3978, 3979, 3988, 3989, 3990, 3991, 4072, 4073, 4074, 4075, 4076, 4077, 4078, 4079, 4080, 4081, 4082, 4083, 4084, 4085, 4086, 4087, 4170, 4171, 4172, 4173, 4174, 4175, 4176, 4177, 4178, 4179, 4180, 4181, 4267, 4268, 4269, 4270, 4271, 4272, 4273, 4274, 4275, 4276, 4365, 4366, 4367, 4368, 4369, 4370, 4462, 4463, 4464, 4465 } },
		},
	},
}

local DefaultMask = MASKS["DemonEye_01"]
local MaskData = {}

function MaskData.Get(id: string?): TotemMask
	if id and MASKS[id] then
		return MASKS[id]
	end
	return DefaultMask
end

function MaskData.WorldToGrid(mask: TotemMask, x: number, y: number): (number?, number?)
	local spanX = mask.maxX - mask.minX
	local spanY = mask.maxY - mask.minY
	if spanX <= 1e-6 or spanY <= 1e-6 then
		return nil, nil
	end
	local u = (x - mask.minX) / spanX
	local v = (mask.maxY - y) / spanY
	if u < 0 or u >= 1 or v < 0 or v >= 1 then
		return nil, nil
	end
	local gx = math.clamp(math.floor(u * mask.gridSize), 0, mask.gridSize - 1)
	local gy = math.clamp(math.floor(v * mask.gridSize), 0, mask.gridSize - 1)
	return gx, gy
end

function MaskData.IsValidCell(mask: TotemMask, gx: number, gy: number): boolean
	if gx < 0 or gx >= mask.gridSize or gy < 0 or gy >= mask.gridSize then
		return false
	end
	local idx = gy * mask.gridSize + gx
	local byteVal = buffer.readu8(mask.bits, math.floor(idx / 8))
	return bit32.btest(byteVal, bit32.lshift(1, idx % 8))
end

function MaskData.HasAnyValidCell(mask: TotemMask, x: number, y: number, radius: number): boolean
	local spanX = mask.maxX - mask.minX
	local spanY = mask.maxY - mask.minY
	if spanX <= 1e-6 or spanY <= 1e-6 or radius <= 0 then
		return false
	end
	local n = mask.gridSize
	local gxMin = math.max(0, math.floor(((x - radius - mask.minX) / spanX) * n))
	local gxMax = math.min(n - 1, math.floor(((x + radius - mask.minX) / spanX) * n))
	local gyMin = math.max(0, math.floor(((mask.maxY - (y + radius)) / spanY) * n))
	local gyMax = math.min(n - 1, math.floor(((mask.maxY - (y - radius)) / spanY) * n))
	local radiusSq = radius * radius
	for gy = gyMin, gyMax do
		local cy = mask.maxY - ((gy + 0.5) / n) * spanY
		local dy = cy - y
		for gx = gxMin, gxMax do
			local cx = mask.minX + ((gx + 0.5) / n) * spanX
			local dx = cx - x
			if dx * dx + dy * dy <= radiusSq and MaskData.IsValidCell(mask, gx, gy) then
				return true
			end
		end
	end
	return false
end

function MaskData.StampCircle(mask: TotemMask, x: number, y: number, radius: number, covered: { [number]: boolean }): number
	local spanX = mask.maxX - mask.minX
	local spanY = mask.maxY - mask.minY
	if spanX <= 1e-6 or spanY <= 1e-6 or radius <= 0 then
		return 0
	end
	local n = mask.gridSize
	local gxMin = math.max(0, math.floor(((x - radius - mask.minX) / spanX) * n))
	local gxMax = math.min(n - 1, math.floor(((x + radius - mask.minX) / spanX) * n))
	local gyMin = math.max(0, math.floor(((mask.maxY - (y + radius)) / spanY) * n))
	local gyMax = math.min(n - 1, math.floor(((mask.maxY - (y - radius)) / spanY) * n))
	local radiusSq = radius * radius
	local added = 0
	for gy = gyMin, gyMax do
		local cy = mask.maxY - ((gy + 0.5) / n) * spanY
		local dy = cy - y
		local rowBase = gy * n
		for gx = gxMin, gxMax do
			local cx = mask.minX + ((gx + 0.5) / n) * spanX
			local dx = cx - x
			if dx * dx + dy * dy <= radiusSq and MaskData.IsValidCell(mask, gx, gy) then
				local key = rowBase + gx
				if not covered[key] then
					covered[key] = true
					added += 1
				end
			end
		end
	end
	return added
end

function MaskData.StampSegment(
	mask: TotemMask,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	radius: number,
	covered: { [number]: boolean }
): number
	local dx = x1 - x0
	local dy = y1 - y0
	local dist = math.sqrt(dx * dx + dy * dy)
	local step = math.max(radius * 0.45, 0.02)
	local steps = math.max(1, math.ceil(dist / step))
	local total = 0
	for i = 0, steps do
		local alpha = i / steps
		total += MaskData.StampCircle(mask, x0 + dx * alpha, y0 + dy * alpha, radius, covered)
	end
	return total
end

function MaskData.ArePartsCovered(mask: TotemMask, covered: { [number]: boolean }, minRatio: number?): boolean
	local partCells = mask.partCells
	if not partCells or #partCells == 0 then
		return true
	end
	local ratio = if minRatio and minRatio > 0 then math.min(minRatio, 1) else 0.85
	for _, entry in partCells do
		if entry.count > 0 then
			local required = math.max(1, math.ceil(entry.count * ratio))
			local hits = 0
			for _, idx in entry.cells do
				if covered[idx] then
					hits += 1
				end
			end
			if hits < required then
				return false
			end
		end
	end
	return true
end

function MaskData.ComputeProgress(
	coveredCount: number,
	totalCells: number,
	threshold: number?,
	mask: TotemMask?,
	covered: { [number]: boolean }?,
	partMinRatio: number?
): number
	local ratio = if threshold and threshold > 0 then math.min(threshold, 1) else 0.97
	local target = math.max(1, math.floor(totalCells * ratio))
	local progress = math.min(1, coveredCount / target)
	if progress >= 1 and mask and covered and not MaskData.ArePartsCovered(mask, covered, partMinRatio) then
		return 0.99
	end
	return progress
end

return MaskData
