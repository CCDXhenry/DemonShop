-- 画符指针清理：3D 画笔接管后统一隐藏旧版 2D 画笔图与 2D 笔尖圆点/光晕
--!strict
local Pointer = {}

local function CleanupLegacyEffects(root: Frame): ()
	for _, name in { "BrushTipSoftDot", "BrushTipGlow", "BrushTipAmbientGlow" } do
		local node = root:FindFirstChild(name)
		if node then
			node:Destroy()
		end
	end
	for _, child in root:GetChildren() do
		if string.sub(child.Name, 1, 18) == "BrushTrailSegment_" then
			child:Destroy()
		end
	end
end

function Pointer.TriggerTipGlow(root: Frame): ()
	CleanupLegacyEffects(root)
end

function Pointer.PlaceBrush(root: Frame, _screen: Vector2, _visible: boolean, _pressed: boolean): ()
	CleanupLegacyEffects(root)
	local brush = root:FindFirstChild("PaintBrushCursorImage")
	if brush and brush:IsA("GuiObject") then
		brush.Visible = false
	end
end

function Pointer.HideLegacyCursor(root: Frame): ()
	local cursor = root:FindFirstChild("PaintCursorFrame")
	if cursor and cursor:IsA("GuiObject") then
		cursor.Visible = false
	end
end

return Pointer
