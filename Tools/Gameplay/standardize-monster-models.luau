-- 标准化怪物模型结构（RootPart 底部中心锚点 + VfxInstance 包围盒 + AttackTriggerRange/AttackHitRange 唯一范围实例）
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type VolumePreset = {
	triggerSize: Vector3,
	triggerOffsetY: number,
	hitSize: Vector3,
	hitOffset: Vector3,
}

export type StandardizeSpec = {
	name: string,
	baseScale: number,
	useLiveGrounding: boolean?,
	volumes: VolumePreset,
}

local OLD_OFFSET_ATTRIBUTES = {
	"RootHeightOffset",
	"CombatCenterOffsetY",
	"BillboardOffsetY",
	"EyeHeightOffset",
	"CombatHitRadius",
}

local function ConfigureVolumePart(
	part: Part,
	shape: Enum.PartType,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	transparency: number
): ()
	part.Shape = shape
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.Anchored = true
	part.CastShadow = false
end

local function StandardizeMonsterModel(
	model: Model,
	baseScale: number,
	useLiveGrounding: boolean,
	preset: VolumePreset?
): (Vector3, Vector3)
	for _, attr in OLD_OFFSET_ATTRIBUTES do
		model:SetAttribute(attr, nil)
	end

	local oldRoot = model:FindFirstChild("RootPart")
	if oldRoot then
		oldRoot:Destroy()
	end
	local oldVfx = model:FindFirstChild("VfxInstance")
	if oldVfx then
		oldVfx:Destroy()
	end

	-- 计算纯视觉包围盒前先临时移出已有的范围框实例，避免影响 RootPart 与 VfxInstance 几何
	local existingTrigger = model:FindFirstChild("AttackTriggerRange")
	if existingTrigger then
		existingTrigger.Parent = nil
	end
	local existingHit = model:FindFirstChild("AttackHitRange")
	if existingHit then
		existingHit.Parent = nil
	end

	local hrp = model:FindFirstChild("HumanoidRootPart")
	local bbCFrame, bbSize = model:GetBoundingBox()
	local bottomCenter = bbCFrame.Position - Vector3.new(0, bbSize.Y * 0.5, 0)

	local rootPart = Instance.new("Part")
	rootPart.Name = "RootPart"
	rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
	rootPart.CFrame = CFrame.new(bottomCenter.X, bottomCenter.Y + 0.1, bottomCenter.Z)
	rootPart.Transparency = 1
	rootPart.CanCollide = false
	rootPart.CanTouch = false
	rootPart.CanQuery = false
	rootPart.Massless = true
	rootPart.Anchored = true
	rootPart.CastShadow = false
	rootPart.Parent = model

	local vfxInstance = Instance.new("Part")
	vfxInstance.Name = "VfxInstance"
	vfxInstance.Size = bbSize
	vfxInstance.CFrame = bbCFrame
	vfxInstance.Transparency = 1
	vfxInstance.CanCollide = false
	vfxInstance.CanTouch = false
	vfxInstance.CanQuery = false
	vfxInstance.Massless = true
	vfxInstance.Anchored = true
	vfxInstance.CastShadow = false
	vfxInstance.Parent = model

	local wVfx = Instance.new("WeldConstraint")
	wVfx.Name = "RootPart_To_VfxInstance"
	wVfx.Part0 = rootPart
	wVfx.Part1 = vfxInstance
	wVfx.Parent = rootPart

	if hrp and hrp:IsA("BasePart") then
		local wHrp = Instance.new("WeldConstraint")
		wHrp.Name = "RootPart_To_HumanoidRootPart"
		wHrp.Part0 = rootPart
		wHrp.Part1 = hrp
		wHrp.Parent = rootPart
	end

	local triggerPart: BasePart
	if existingTrigger and existingTrigger:IsA("BasePart") then
		existingTrigger.Parent = model
		triggerPart = existingTrigger
	else
		if existingTrigger then
			existingTrigger:Destroy()
		end
		local created = Instance.new("Part")
		created.Name = "AttackTriggerRange"
		local tSize = if preset then preset.triggerSize else Vector3.new(6.0, 6.4, 6.4)
		local tOffY = if preset then preset.triggerOffsetY else 2.9
		ConfigureVolumePart(
			created,
			Enum.PartType.Cylinder,
			tSize,
			rootPart.CFrame * CFrame.new(0, tOffY, 0) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(255, 235, 95),
			0.82
		)
		created.Parent = model
		triggerPart = created
	end
	triggerPart.Anchored = true
	triggerPart.CanCollide = false
	triggerPart.CanTouch = false
	triggerPart.CanQuery = false
	triggerPart.Massless = true
	triggerPart.CastShadow = false

	local hitPart: BasePart
	if existingHit and existingHit:IsA("BasePart") then
		existingHit.Parent = model
		hitPart = existingHit
	else
		if existingHit then
			existingHit:Destroy()
		end
		local created = Instance.new("Part")
		created.Name = "AttackHitRange"
		local hSize = if preset then preset.hitSize else Vector3.new(5.6, 6.0, 5.8)
		local hOff = if preset then preset.hitOffset else Vector3.new(0, 2.9, -2.0)
		ConfigureVolumePart(
			created,
			Enum.PartType.Block,
			hSize,
			rootPart.CFrame * CFrame.new(hOff),
			Color3.fromRGB(255, 70, 85),
			0.72
		)
		created.Parent = model
		hitPart = created
	end
	hitPart.Anchored = true
	hitPart.CanCollide = false
	hitPart.CanTouch = false
	hitPart.CanQuery = false
	hitPart.Massless = true
	hitPart.CastShadow = false

	local wTrig = Instance.new("WeldConstraint")
	wTrig.Name = "RootPart_To_AttackTriggerRange"
	wTrig.Part0 = rootPart
	wTrig.Part1 = triggerPart
	wTrig.Parent = rootPart

	local wHit = Instance.new("WeldConstraint")
	wHit.Name = "RootPart_To_AttackHitRange"
	wHit.Part0 = rootPart
	wHit.Part1 = hitPart
	wHit.Parent = rootPart

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart")
			and desc ~= rootPart
			and desc ~= vfxInstance
			and desc ~= triggerPart
			and desc ~= hitPart
		then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.Massless = true
		end
	end

	model.PrimaryPart = rootPart
	model.WorldPivot = rootPart.CFrame
	model:SetAttribute("BaseScale", baseScale)
	if useLiveGrounding then
		model:SetAttribute("UseLiveGrounding", true)
	else
		model:SetAttribute("UseLiveGrounding", nil)
	end

	return bbSize, rootPart.Position
end

local DEFAULT_SPECS: { StandardizeSpec } = {
	{
		name = "MonsterA_Fog",
		baseScale = 0.552,
		useLiveGrounding = false,
		volumes = {
			triggerSize = Vector3.new(6.0, 6.4, 6.4),
			triggerOffsetY = 2.9,
			hitSize = Vector3.new(5.6, 6.0, 5.8),
			hitOffset = Vector3.new(0, 2.9, -2.0),
		},
	},
	{
		name = "MonsterB_Ritual",
		baseScale = 1.152,
		useLiveGrounding = false,
		volumes = {
			triggerSize = Vector3.new(5.5, 5.2, 5.2),
			triggerOffsetY = 2.65,
			hitSize = Vector3.new(4.4, 5.5, 4.6),
			hitOffset = Vector3.new(0, 2.65, -1.3),
		},
	},
	{
		name = "MonsterC_Hatch",
		baseScale = 1.641,
		useLiveGrounding = true,
		volumes = {
			triggerSize = Vector3.new(8.0, 18.0, 18.0),
			triggerOffsetY = 3.9,
			hitSize = Vector3.new(13.0, 8.0, 13.0),
			hitOffset = Vector3.new(0, 3.9, -4.5),
		},
	},
}

local modelsFolder = ReplicatedStorage:FindFirstChild("Models")
local charsFolder = if modelsFolder then modelsFolder:FindFirstChild("Characters") else nil
if charsFolder then
	local logs: { string } = {}
	for _, spec in DEFAULT_SPECS do
		local m = charsFolder:FindFirstChild(spec.name)
		if m and m:IsA("Model") then
			local bbSize, rootPos = StandardizeMonsterModel(m, spec.baseScale, spec.useLiveGrounding == true, spec.volumes)
			table.insert(logs, string.format(
				"%s: Scale=%.3f VfxSize=(%.2f,%.2f,%.2f) RootY=%.3f",
				spec.name, m:GetScale(), bbSize.X, bbSize.Y, bbSize.Z, rootPos.Y
			))
		else
			table.insert(logs, spec.name .. ": NOT FOUND")
		end
	end
	print(table.concat(logs, "\n"))
end

return {
	StandardizeMonsterModel = StandardizeMonsterModel,
}
