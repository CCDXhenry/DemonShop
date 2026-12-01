-- 搬运工具模板构建器：程序化拼装 CarryRig_T1~T4（背架、铁篮、露营拖车、超市购物车）并设置挂点与车轮驱动
--!strict

local function BuildCarryRigs(models: Instance): string
	local rgb = Color3.fromRGB
	local steel = rgb(164, 173, 186)
	local darkMetal = rgb(58, 63, 72)
	local rubber = rgb(34, 36, 40)
	local hubColor = rgb(210, 215, 224)
	local strapDark = rgb(44, 42, 48)
	local wagonCloth = rgb(62, 78, 66)
	local wagonTrim = rgb(40, 44, 48)
	local cartRed = rgb(210, 46, 52)
	local wireSilver = rgb(196, 204, 214)

	local v = Vector3.new
	local cylinder = Enum.PartType.Cylinder

	local function newModel(id: string): Model
		local result = Instance.new("Model")
		result.Name = "CarryRig_" .. id
		return result
	end

	local function makePart(
		parent: Instance,
		name: string,
		size: Vector3,
		at: Vector3,
		color: Color3,
		material: Enum.Material?,
		shape: Enum.PartType?,
		angle: Vector3?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		local r = angle or Vector3.zero
		p.CFrame = CFrame.new(at) * CFrame.Angles(math.rad(r.X), math.rad(r.Y), math.rad(r.Z))
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.Shape = shape or Enum.PartType.Block
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.Parent = parent
		return p
	end

	local function weldParts(p0: BasePart, p1: BasePart, name: string): ()
		local w = Instance.new("WeldConstraint")
		w.Name = name
		w.Part0 = p0
		w.Part1 = p1
		w.Parent = p0
	end

	local function setupRoot(rig: Model): Part
		local root = makePart(rig, "RootPart", v(0.2, 0.2, 0.2), Vector3.zero, steel)
		root.Transparency = 1
		root.CastShadow = false
		rig.PrimaryPart = root
		return root
	end

	local function weldFrameParts(rig: Model, root: Part, excluded: { [BasePart]: boolean }): ()
		for _, child in rig:GetDescendants() do
			if child:IsA("BasePart") and child ~= root and not excluded[child] then
				weldParts(root, child, "Weld_" .. child.Name)
			end
		end
	end

	local function addWheel(
		rig: Model,
		root: Part,
		index: number,
		pos: Vector3,
		radius: number,
		width: number,
		excluded: { [BasePart]: boolean }
	): ()
		local diameter = radius * 2
		-- Cylinder 默认轴向为局部 X，绕局部 X 轴旋转即为前后滚动
		local wheel = makePart(rig, "Wheel_" .. index, v(width, diameter, diameter), pos, rubber, Enum.Material.SmoothPlastic, cylinder)
		excluded[wheel] = true

		local motor = Instance.new("Motor6D")
		motor.Name = "WheelMotor_" .. index
		motor.Part0 = root
		motor.Part1 = wheel
		motor.C0 = root.CFrame:ToObjectSpace(wheel.CFrame)
		motor.C1 = CFrame.identity
		motor.Parent = root

		local spoke = makePart(
			rig,
			"WheelSpoke_" .. index,
			v(width + 0.03, diameter * 0.72, math.max(0.08, radius * 0.34)),
			pos,
			hubColor,
			Enum.Material.Metal
		)
		excluded[spoke] = true
		weldParts(wheel, spoke, "WeldSpoke_" .. index)

		local hub = makePart(
			rig,
			"WheelHub_" .. index,
			v(width + 0.05, radius * 0.7, radius * 0.7),
			pos,
			darkMetal,
			Enum.Material.Metal,
			cylinder
		)
		excluded[hub] = true
		weldParts(wheel, hub, "WeldHub_" .. index)
	end

	-- 辅助：围绕矩形区域创建铁丝围栏（角柱 + 多层横栏 + 竖向铁丝）
	local function addWireBasketWalls(
		rig: Model,
		minY: number,
		height: number,
		halfW: number,
		halfD: number,
		ringHeights: { number },
		ribSpacing: number,
		wireThick: number,
		postThick: number,
		color: Color3,
		prefix: string
	): ()
		local midY = minY + height * 0.5
		-- 四角立柱
		for ix, sx in { -1, 1 } do
			for iz, sz in { -1, 1 } do
				makePart(
					rig,
					string.format("%s_Corner_%d_%d", prefix, ix, iz),
					v(postThick, height, postThick),
					v(sx * halfW, midY, sz * halfD),
					color,
					Enum.Material.Metal
				)
			end
		end
		-- 水平环绕铁丝框
		for rIdx, ry in ringHeights do
			makePart(rig, string.format("%s_RingF_%d", prefix, rIdx), v(halfW * 2 + wireThick, wireThick, wireThick), v(0, ry, -halfD), color, Enum.Material.Metal)
			makePart(rig, string.format("%s_RingB_%d", prefix, rIdx), v(halfW * 2 + wireThick, wireThick, wireThick), v(0, ry, halfD), color, Enum.Material.Metal)
			makePart(rig, string.format("%s_RingL_%d", prefix, rIdx), v(wireThick, wireThick, halfD * 2 + wireThick), v(-halfW, ry, 0), color, Enum.Material.Metal)
			makePart(rig, string.format("%s_RingR_%d", prefix, rIdx), v(wireThick, wireThick, halfD * 2 + wireThick), v(halfW, ry, 0), color, Enum.Material.Metal)
		end
		-- 前后竖向铁丝
		local xCount = math.max(2, math.floor((halfW * 2) / ribSpacing) - 1)
		for i = 1, xCount do
			local x = -halfW + (halfW * 2) * (i / (xCount + 1))
			makePart(rig, string.format("%s_RibF_%d", prefix, i), v(wireThick * 0.8, height, wireThick * 0.8), v(x, midY, -halfD), color, Enum.Material.Metal)
			makePart(rig, string.format("%s_RibB_%d", prefix, i), v(wireThick * 0.8, height, wireThick * 0.8), v(x, midY, halfD), color, Enum.Material.Metal)
		end
		-- 左右竖向铁丝
		local zCount = math.max(2, math.floor((halfD * 2) / ribSpacing) - 1)
		for i = 1, zCount do
			local z = -halfD + (halfD * 2) * (i / (zCount + 1))
			makePart(rig, string.format("%s_RibL_%d", prefix, i), v(wireThick * 0.8, height, wireThick * 0.8), v(-halfW, midY, z), color, Enum.Material.Metal)
			makePart(rig, string.format("%s_RibR_%d", prefix, i), v(wireThick * 0.8, height, wireThick * 0.8), v(halfW, midY, z), color, Enum.Material.Metal)
		end
	end

	-- 1. Lv.2 搬运背架 (CarryRig_T1)
	local frame = newModel("T1")
	local frameRoot = setupRoot(frame)
	frame:SetAttribute("CarryMode", "Back")
	frame:SetAttribute("MountOffset", CFrame.new(0, 0.1, 1.05))
	for i, sx in { -1, 1 } do
		makePart(frame, "SideRail_" .. i, v(0.16, 3.6, 0.16), v(sx * 0.86, 1.05, -0.1), steel, Enum.Material.Metal)
		makePart(frame, "ShelfArm_" .. i, v(0.16, 0.16, 1.45), v(sx * 0.86, -0.75, 0.55), steel, Enum.Material.Metal)
		makePart(frame, "SideBrace_" .. i, v(0.1, 0.1, 1.15), v(sx * 0.86, -0.32, 0.48), darkMetal, Enum.Material.Metal, nil, v(-42, 0, 0))
		makePart(frame, "Strap_" .. i, v(0.24, 1.7, 0.12), v(sx * 0.56, 0.25, -0.26), strapDark, Enum.Material.Fabric)
	end
	makePart(frame, "TopBar", v(1.88, 0.18, 0.18), v(0, 2.82, -0.1), steel, Enum.Material.Metal)
	makePart(frame, "UpperCross", v(1.66, 0.14, 0.14), v(0, 1.78, -0.1), darkMetal, Enum.Material.Metal)
	makePart(frame, "MidCross", v(1.66, 0.14, 0.14), v(0, 0.72, -0.1), darkMetal, Enum.Material.Metal)
	makePart(frame, "BackPad", v(1.2, 1.2, 0.12), v(0, 0.1, -0.2), strapDark, Enum.Material.Fabric)
	makePart(frame, "ShelfFrontCross", v(1.88, 0.14, 0.16), v(0, -0.75, 0.52), darkMetal, Enum.Material.Metal)
	makePart(frame, "ShelfLip", v(1.88, 0.3, 0.14), v(0, -0.62, 1.22), steel, Enum.Material.Metal)
	weldFrameParts(frame, frameRoot, {})

	-- 2. Lv.3 带轮小铁篮 (CarryRig_T2)
	local basket = newModel("T2")
	local basketRoot = setupRoot(basket)
	local basketExcluded: { [BasePart]: boolean } = {}
	basket:SetAttribute("CarryMode", "Trail")
	basket:SetAttribute("TrailDistance", 4.2)
	basket:SetAttribute("GroundOffset", 0.0)
	basket:SetAttribute("WheelRadius", 0.35)
	makePart(basket, "BasePlate", v(3.1, 0.14, 2.8), v(0, 0.76, 0), darkMetal, Enum.Material.Metal)
	makePart(basket, "BaseCross", v(2.9, 0.12, 2.6), v(0, 0.68, 0), wireSilver, Enum.Material.Metal)
	addWireBasketWalls(basket, 0.82, 1.85, 1.52, 1.38, { 1.15, 1.65, 2.15, 2.64 }, 0.48, 0.08, 0.12, wireSilver, "Basket")
	for i, sx in { -1, 1 } do
		makePart(basket, "TowArm_" .. i, v(0.1, 0.1, 1.05), v(sx * 0.58, 2.45, -1.78), wireSilver, Enum.Material.Metal, nil, v(28, 0, 0))
	end
	makePart(basket, "TowGrip", v(1.28, 0.15, 0.15), v(0, 2.7, -2.22), darkMetal, Enum.Material.SmoothPlastic)
	local basketWheelIdx = 0
	for _, sz in { -1.05, 1.05 } do
		for _, sx in { -1.25, 1.25 } do
			basketWheelIdx += 1
			makePart(basket, "CasterStem_" .. basketWheelIdx, v(0.16, 0.36, 0.16), v(sx, 0.56, sz), darkMetal, Enum.Material.Metal)
			addWheel(basket, basketRoot, basketWheelIdx, v(sx, 0.35, sz), 0.35, 0.24, basketExcluded)
		end
	end
	weldFrameParts(basket, basketRoot, basketExcluded)

	-- 3. Lv.4 折叠露营拖车 (CarryRig_T3)
	local wagon = newModel("T3")
	local wagonRoot = setupRoot(wagon)
	local wagonExcluded: { [BasePart]: boolean } = {}
	wagon:SetAttribute("CarryMode", "Trail")
	wagon:SetAttribute("TrailDistance", 5.4)
	wagon:SetAttribute("GroundOffset", 0.0)
	wagon:SetAttribute("WheelRadius", 0.55)
	-- 车斗底板与四面折叠布壁
	makePart(wagon, "TubFloor", v(3.8, 0.18, 4.4), v(0, 1.05, 0), wagonTrim, Enum.Material.Metal)
	makePart(wagon, "WallFront", v(3.84, 1.75, 0.16), v(0, 1.98, -2.14), wagonCloth, Enum.Material.Fabric)
	makePart(wagon, "WallBack", v(3.84, 1.75, 0.16), v(0, 1.98, 2.14), wagonCloth, Enum.Material.Fabric)
	makePart(wagon, "WallLeft", v(0.16, 1.75, 4.32), v(-1.86, 1.98, 0), wagonCloth, Enum.Material.Fabric)
	makePart(wagon, "WallRight", v(0.16, 1.75, 4.32), v(1.86, 1.98, 0), wagonCloth, Enum.Material.Fabric)
	-- 顶部深色包边
	makePart(wagon, "RimFront", v(3.96, 0.16, 0.22), v(0, 2.86, -2.14), wagonTrim, Enum.Material.SmoothPlastic)
	makePart(wagon, "RimBack", v(3.96, 0.16, 0.22), v(0, 2.86, 2.14), wagonTrim, Enum.Material.SmoothPlastic)
	makePart(wagon, "RimLeft", v(0.22, 0.16, 4.42), v(-1.86, 2.86, 0), wagonTrim, Enum.Material.SmoothPlastic)
	makePart(wagon, "RimRight", v(0.22, 0.16, 4.42), v(1.86, 2.86, 0), wagonTrim, Enum.Material.SmoothPlastic)
	-- 侧面 X 型金属折叠支架与四角立管
	for ix, sx in { -1, 1 } do
		for iz, sz in { -1, 1 } do
			makePart(wagon, string.format("Post_%d_%d", ix, iz), v(0.16, 1.95, 0.16), v(sx * 1.88, 1.9, sz * 2.14), darkMetal, Enum.Material.Metal)
		end
		makePart(wagon, "XBraceA_" .. ix, v(0.12, 0.12, 4.45), v(sx * 1.96, 1.92, 0), steel, Enum.Material.Metal, nil, v(24, 0, 0))
		makePart(wagon, "XBraceB_" .. ix, v(0.12, 0.12, 4.45), v(sx * 1.96, 1.92, 0), steel, Enum.Material.Metal, nil, v(-24, 0, 0))
		makePart(wagon, "BottomRail_" .. ix, v(0.16, 0.16, 4.45), v(sx * 1.78, 0.88, 0), darkMetal, Enum.Material.Metal)
	end
	-- 前后车轴与前方牵引杆
	makePart(wagon, "AxleFront", v(3.55, 0.16, 0.16), v(0, 0.55, -1.75), darkMetal, Enum.Material.Metal)
	makePart(wagon, "AxleBack", v(3.55, 0.16, 0.16), v(0, 0.55, 1.75), darkMetal, Enum.Material.Metal)
	makePart(wagon, "TowPole", v(0.16, 0.16, 1.65), v(0, 1.72, -2.75), darkMetal, Enum.Material.Metal, nil, v(48, 0, 0))
	makePart(wagon, "TowHandle", v(0.95, 0.18, 0.18), v(0, 2.34, -3.32), wagonTrim, Enum.Material.SmoothPlastic)
	local wagonWheelIdx = 0
	for _, sz in { -1.75, 1.75 } do
		for _, sx in { -1.88, 1.88 } do
			wagonWheelIdx += 1
			addWheel(wagon, wagonRoot, wagonWheelIdx, v(sx, 0.55, sz), 0.55, 0.42, wagonExcluded)
		end
	end
	weldFrameParts(wagon, wagonRoot, wagonExcluded)

	-- 4. Lv.5 超市购物车 (CarryRig_T4)
	local cart = newModel("T4")
	local cartRoot = setupRoot(cart)
	local cartExcluded: { [BasePart]: boolean } = {}
	cart:SetAttribute("CarryMode", "Trail")
	cart:SetAttribute("TrailDistance", 6.2)
	cart:SetAttribute("GroundOffset", 0.0)
	cart:SetAttribute("WheelRadius", 0.4)
	-- 底部管架底盘
	for i, sx in { -1, 1 } do
		makePart(cart, "LowerRail_" .. i, v(0.16, 0.16, 4.85), v(sx * 1.68, 0.85, 0), steel, Enum.Material.Metal)
		makePart(cart, "RearStrut_" .. i, v(0.16, 2.65, 0.16), v(sx * 1.85, 2.15, 2.18), steel, Enum.Material.Metal, nil, v(-12, 0, 0))
		makePart(cart, "FrontStrut_" .. i, v(0.16, 1.05, 0.16), v(sx * 1.68, 1.32, -2.05), steel, Enum.Material.Metal, nil, v(12, 0, 0))
		makePart(cart, "HandleArm_" .. i, v(0.16, 0.16, 0.72), v(sx * 1.98, 4.35, -2.55), steel, Enum.Material.Metal, nil, v(25, 0, 0))
	end
	makePart(cart, "LowerCrossF", v(3.52, 0.16, 0.16), v(0, 0.85, -2.35), steel, Enum.Material.Metal)
	makePart(cart, "LowerCrossB", v(3.52, 0.16, 0.16), v(0, 0.85, 2.35), steel, Enum.Material.Metal)
	makePart(cart, "LowerTray", v(3.2, 0.08, 4.4), v(0, 0.9, 0), wireSilver, Enum.Material.Metal)
	-- 抬高式大型铁丝网篮
	makePart(cart, "BasketFloor", v(4.0, 0.14, 4.8), v(0, 1.75, 0), wireSilver, Enum.Material.Metal)
	addWireBasketWalls(cart, 1.82, 2.45, 1.98, 2.38, { 2.25, 2.85, 3.45, 4.22 }, 0.55, 0.09, 0.14, wireSilver, "Cart")
	-- 红色防撞边角与推车把手（朝向玩家方）
	makePart(cart, "HandleGrip", v(4.12, 0.22, 0.22), v(0, 4.5, -2.85), cartRed, Enum.Material.SmoothPlastic)
	makePart(cart, "FrontBumper", v(4.08, 0.16, 0.16), v(0, 4.25, -2.4), cartRed, Enum.Material.SmoothPlastic)
	local cartWheelIdx = 0
	for _, sz in { -2.0, 2.0 } do
		for _, sx in { -1.68, 1.68 } do
			cartWheelIdx += 1
			makePart(cart, "CasterFork_" .. cartWheelIdx, v(0.18, 0.42, 0.18), v(sx, 0.62, sz), darkMetal, Enum.Material.Metal)
			addWheel(cart, cartRoot, cartWheelIdx, v(sx, 0.4, sz), 0.4, 0.28, cartExcluded)
		end
	end
	weldFrameParts(cart, cartRoot, cartExcluded)

	local carryRigs = models:FindFirstChild("CarryRigs")
	if not carryRigs then
		local created = Instance.new("Folder")
		created.Name = "CarryRigs"
		created.Parent = models
		carryRigs = created
	end
	for _, rig in { frame, basket, wagon, cart } do
		local oldRoot = models:FindFirstChild(rig.Name)
		if oldRoot then oldRoot:Destroy() end
		local previous = (carryRigs :: Folder):FindFirstChild(rig.Name)
		if previous then previous:Destroy() end
		rig.Parent = carryRigs
	end
	for _, folderName in { "Previews", "PersonalShopPreviews" } do
		local previews = models:FindFirstChild(folderName)
		if previews then
			for _, id in { "T1", "T2", "T3", "T4" } do
				local old = previews:FindFirstChild(id)
				if old then old:Destroy() end
			end
		end
	end
	return "Installed Models.CarryRigs.CarryRig_T1 through CarryRig_T4"
end

local function RunInStudioEdit(): string
	assert(not game:GetService("RunService"):IsRunning(), "DemonShop Edit mode required")
	local models = game:GetService("ReplicatedStorage"):FindFirstChild("Models")
	assert(models and models:IsA("Folder"), "ReplicatedStorage.Models is required")
	return BuildCarryRigs(models)
end

return RunInStudioEdit()
