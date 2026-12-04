-- 白膜符文 3D 实景调试侧边栏面板：图腾目录、原图缩略图、真实画符桌预览、3D 试画与逐部位覆盖率排查
--!strict
local AssetService = game:GetService("AssetService")
local StudioService = game:GetService("StudioService")

local DataBridge = require(script.Parent.Parent.Core.DataBridge)
local TotemBaker = require(script.Parent.Parent.Core.TotemBaker)
local Stage3D = require(script.Parent.Parent.Preview.Stage3D)
local ThemeHelper = require(script.Parent.ThemeHelper)

local TotemPanel = {}
TotemPanel.__index = TotemPanel

export type ViewportHooks = {
	SetActive: (enabled: boolean, onPointer: ((Vector3, Vector3, boolean, boolean) -> ())?, onRelease: (() -> ())?) -> (),
}

type CachedSource = {
	rawPixels: buffer,
	rawW: number,
	rawH: number,
	uvPixels: buffer,
}

export type Panel = typeof(setmetatable({} :: {
	root: Frame,
	pal: ThemeHelper.Palette,
	stage: Stage3D.Controller,
	viewport: ViewportHooks,
	parts: { [string]: TotemBaker.PartSource }?,
	bounds: TotemBaker.ProjectionBounds?,
	randomEnabled: boolean,
	defaultId: string,
	drafts: { DataBridge.TotemDraft },
	selectedIdx: number,
	previewProgress: number,
	paintMode: boolean,
	highlightPart: string?,
	sourceCache: { [string]: CachedSource },
	listScroll: ScrollingFrame,
	propScroll: ScrollingFrame,
	thumbImage: ImageLabel,
	thumbEditable: EditableImage?,
	partStatsLabel: TextLabel,
	statusLabel: TextLabel,
	warnLabel: TextLabel,
	modeFreeBtn: TextButton,
	modePaintBtn: TextButton,
}, TotemPanel))

local function UpdateThumbnail(self: Panel, raw: buffer, rawW: number, rawH: number): ()
	if not self.thumbEditable then
		local ok, ed = pcall(function(): EditableImage
			return AssetService:CreateEditableImage({ Size = Vector2.new(96, 96) })
		end)
		if ok and ed then
			self.thumbEditable = ed
			self.thumbImage.ImageContent = Content.fromObject(ed)
		end
	end
	local ed = self.thumbEditable
	if not ed then
		return
	end
	local out = buffer.create(96 * 96 * 4)
	for y = 0, 95 do
		local sy = math.clamp(math.floor((y + 0.5) * rawH / 96), 0, rawH - 1)
		local row = y * 96
		for x = 0, 95 do
			local sx = math.clamp(math.floor((x + 0.5) * rawW / 96), 0, rawW - 1)
			buffer.writeu32(out, (row + x) * 4, buffer.readu32(raw, (sy * rawW + sx) * 4))
		end
	end
	pcall(function()
		ed:WritePixelsBuffer(Vector2.zero, Vector2.new(96, 96), out)
	end)
end

local function RefreshModeButtons(self: Panel): ()
	self.modeFreeBtn.BackgroundColor3 = if not self.paintMode then self.pal.accent else self.pal.card
	self.modeFreeBtn.TextColor3 = if not self.paintMode then self.pal.accentText else self.pal.text
	self.modePaintBtn.BackgroundColor3 = if self.paintMode then self.pal.accent else self.pal.card
	self.modePaintBtn.TextColor3 = if self.paintMode then self.pal.accentText else self.pal.text
end

local function RefreshPartStats(self: Panel): ()
	if not self.paintMode then
		self.partStatsLabel.Text = "部位覆盖率：切到「3D 试画」后直接在 Studio 白膜表面涂抹即可实时检测"
		return
	end
	local overall, reports, completed, worstPart = self.stage:ComputeTotemStats()
	local segs: { string } = {}
	for _, r in reports do
		table.insert(segs, string.format("%s%s:%d%%", if r.ok then "✓" else "✗", r.id, math.round(r.pct * 100)))
	end
	self.highlightPart = worstPart
	local d = self.drafts[self.selectedIdx]
	if d then
		self.stage:UpdateTotemDraft(d, worstPart)
	end
	self.partStatsLabel.Text = string.format(
		"试画 %d%% %s\n%s",
		math.round(overall * 100),
		if completed then "✅ 全部位达标完成!" elseif overall >= 0.99 then "⚠ 青色高亮部位未达标" else "",
		if #segs > 0 then table.concat(segs, "  ") else "无部位数据"
	)
end

local function RefreshList(self: Panel): ()
	for _, c in self.listScroll:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	for i, d in self.drafts do
		local selected = i == self.selectedIdx
		local prefix = if d.enabled then "● " else "○ "
		local suffix = if d.id == self.defaultId then " [默认]" else ""
		local dirty = if d.isDirty then " *" else ""
		local btn = ThemeHelper.MakeButton(
			self.listScroll,
			prefix .. d.id .. suffix .. dirty,
			if selected then self.pal.accent else self.pal.card,
			if selected then self.pal.accentText else self.pal.text,
			24
		)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.TextSize = 11
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 6)
		pad.Parent = btn
		btn.MouseButton1Click:Connect(function()
			self.selectedIdx = i
			self:SelectCurrent()
		end)
	end
end

local function SyncStage(self: Panel): ()
	local d = self.drafts[self.selectedIdx]
	if not d then
		return
	end
	local key = d.maskTextureUri .. "|" .. d.sourceType
	local cached = self.sourceCache[key]
	if cached then
		UpdateThumbnail(self, cached.rawPixels, cached.rawW, cached.rawH)
		local p = if self.paintMode then 0 else self.previewProgress
		local ok, err = self.stage:ShowTotem(cached.uvPixels, self.parts, self.bounds, d, p, 0)
		if not ok and err then
			self.statusLabel.Text = "3D 实景提示: " .. err
		end
	end
	RefreshPartStats(self)
end

local function LoadTextureAndBake(self: Panel, d: DataBridge.TotemDraft, forceBake: boolean): ()
	local uri = d.maskTextureUri
	if uri == "" then
		self.statusLabel.Text = "请先选本地 PNG 或填入 rbxassetid://"
		return
	end
	local isTemp = string.sub(uri, 1, 13) ~= "rbxassetid://"
	self.warnLabel.Visible = isTemp
	if isTemp then
		self.warnLabel.Text = "⚠ 本地临时预览图，定稿请上传并改填正式 rbxassetid://"
	end

	local key = uri .. "|" .. d.sourceType
	if not forceBake and self.sourceCache[key] then
		SyncStage(self)
		return
	end

	self.statusLabel.Text = "正在加载并投影到 3D 白膜: " .. d.id .. " ..."
	task.spawn(function()
		local ok, img = pcall(function(): EditableImage
			return AssetService:CreateEditableImageAsync(Content.fromUri(uri))
		end)
		if not ok or not img then
			self.statusLabel.Text = "贴图加载失败: " .. uri
			return
		end
		local w, h = img.Size.X, img.Size.Y
		local raw = img:ReadPixelsBuffer(Vector2.zero, img.Size)
		img:Destroy()

		if not self.parts or not self.bounds then
			self.statusLabel.Text = "缺少 BodySurfaceData，无法投影"
			return
		end

		local baked = TotemBaker.Bake(raw, w, h, d.sourceType, self.parts, self.bounds, 512)
		if forceBake or d.totalCells == 0 or d.bitsB64 == "" then
			d.gridSize = baked.gridSize
			d.minX = baked.minX
			d.maxX = baked.maxX
			d.minY = baked.minY
			d.maxY = baked.maxY
			d.chestX = baked.chestX
			d.chestY = baked.chestY
			d.maxRadius = baked.maxRadius
			d.totalCells = baked.totalCells
			d.bitsB64 = baked.bitsB64
			d.partCells = baked.partCells
			d.isDirty = true
		end

		self.sourceCache[key] = {
			rawPixels = raw,
			rawW = w,
			rawH = h,
			uvPixels = baked.previewUvPixels,
		}
		self.statusLabel.Text = string.format("3D 已就绪: %s（校验格 %d，部位 %d）", d.id, d.totalCells, #d.partCells)
		RefreshList(self)
		if self.drafts[self.selectedIdx] == d then
			SyncStage(self)
		end
	end)
end

local function SetPaintMode(self: Panel, enabled: boolean): ()
	self.paintMode = enabled
	RefreshModeButtons(self)
	if enabled then
		local brushRadius = DataBridge.GetDefaultBrushRadius()
		self.stage:ResetTotemStroke()
		self.viewport.SetActive(true, function(origin, dir, isDown, _isRight)
			if isDown then
				if self.stage:PaintTotemAtRay(origin, dir, brushRadius) then
					RefreshPartStats(self)
				end
			end
		end, function()
			self.paintMode = false
			RefreshModeButtons(self)
			RefreshPartStats(self)
		end)
	else
		self.viewport.SetActive(false, nil, nil)
		self.highlightPart = nil
		self.stage:ApplyTotemWave(self.previewProgress, 0)
	end
	RefreshPartStats(self)
end

local function RebuildInspector(self: Panel): ()
	for _, c in self.propScroll:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local d = self.drafts[self.selectedIdx]
	if not d then
		return
	end
	local pal = self.pal

	ThemeHelper.MakeSectionLabel(self.propScroll, "基础与贴图源", pal)

	local idBox = Instance.new("TextBox")
	idBox.Size = UDim2.new(1, 0, 0, 24)
	idBox.BackgroundColor3 = pal.input
	idBox.BorderSizePixel = 0
	idBox.Font = Enum.Font.Code
	idBox.TextSize = 11
	idBox.TextColor3 = pal.text
	idBox.ClearTextOnFocus = false
	idBox.Text = d.id
	idBox.Parent = self.propScroll
	ThemeHelper.Corner(idBox, 4)
	ThemeHelper.Stroke(idBox, pal.border, 1)
	idBox.FocusLost:Connect(function()
		local nextId = string.gsub(idBox.Text, "[^%w_%-]", "")
		if nextId ~= "" and nextId ~= d.id then
			if self.defaultId == d.id then
				self.defaultId = nextId
			end
			d.id = nextId
			d.isDirty = true
			RefreshList(self)
		end
		idBox.Text = d.id
	end)

	ThemeHelper.MakeToggleRow(self.propScroll, "参与随机抽取 (Enabled)", d.enabled, pal, function(v)
		d.enabled = v
		d.isDirty = true
		RefreshList(self)
	end)

	local defBtn = ThemeHelper.MakeButton(
		self.propScroll,
		if self.defaultId == d.id then "★ 当前已是默认图腾" else "设为全局默认图腾",
		if self.defaultId == d.id then pal.ok else pal.card,
		if self.defaultId == d.id then Color3.new(0, 0, 0) else pal.text,
		24
	)
	defBtn.MouseButton1Click:Connect(function()
		self.defaultId = d.id
		RefreshList(self)
		RebuildInspector(self)
	end)

	local srcTypeBtn = ThemeHelper.MakeButton(
		self.propScroll,
		"模式: " .. (if d.sourceType == "FrontProjection" then "正面投影直出 (FrontProjection)" else "已烘焙 UV 展开 (UVMask)"),
		pal.card,
		pal.text,
		24
	)
	srcTypeBtn.MouseButton1Click:Connect(function()
		d.sourceType = if d.sourceType == "FrontProjection" then "UVMask" else "FrontProjection"
		d.isDirty = true
		RebuildInspector(self)
		LoadTextureAndBake(self, d, true)
	end)

	local uriBox = Instance.new("TextBox")
	uriBox.Size = UDim2.new(1, 0, 0, 24)
	uriBox.BackgroundColor3 = pal.input
	uriBox.BorderSizePixel = 0
	uriBox.Font = Enum.Font.Code
	uriBox.TextSize = 11
	uriBox.TextColor3 = pal.text
	uriBox.ClearTextOnFocus = false
	uriBox.PlaceholderText = "rbxassetid://..."
	uriBox.Text = d.maskTextureUri
	uriBox.Parent = self.propScroll
	ThemeHelper.Corner(uriBox, 4)
	ThemeHelper.Stroke(uriBox, pal.border, 1)
	uriBox.FocusLost:Connect(function()
		local val = string.gsub(uriBox.Text, "%s+", "")
		if val ~= "" and val ~= d.maskTextureUri then
			if tonumber(val) then
				val = "rbxassetid://" .. val
			end
			d.maskTextureUri = val
			d.isDirty = true
			uriBox.Text = val
			LoadTextureAndBake(self, d, true)
		end
	end)

	local pickBtn = ThemeHelper.MakeButton(self.propScroll, "📂 选本地 PNG 实时预览", pal.accent, pal.accentText, 26)
	pickBtn.MouseButton1Click:Connect(function()
		local ok, file = pcall(function(): File?
			return StudioService:PromptImportFile({ "png" })
		end)
		if ok and file then
			d.maskTextureUri = file:GetTemporaryId()
			d.sourceType = "FrontProjection"
			d.isDirty = true
			uriBox.Text = d.maskTextureUri
			RebuildInspector(self)
			LoadTextureAndBake(self, d, true)
		elseif not ok then
			self.statusLabel.Text = "打开文件选择器失败（需激活 Studio 窗口）"
		end
	end)

	local rebakeBtn = ThemeHelper.MakeButton(self.propScroll, "🔄 重新烘焙 96×96 校验位图", pal.card, pal.text, 24)
	rebakeBtn.MouseButton1Click:Connect(function()
		LoadTextureAndBake(self, d, true)
	end)

	ThemeHelper.MakeSectionLabel(self.propScroll, "覆盖率阈值与笔刷", pal)
	ThemeHelper.MakeNumberRow(self.propScroll, "总覆盖率完成阈值", d.completeThreshold, 0.1, 1, 2, pal, function(v)
		d.completeThreshold = v
		d.isDirty = true
		RefreshPartStats(self)
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "单部位最低覆盖率", d.partMinCoverage, 0, 1, 2, pal, function(v)
		d.partMinCoverage = v
		d.isDirty = true
		RefreshPartStats(self)
	end)
	ThemeHelper.MakeColorRow(self.propScroll, "笔刷主题色", d.brushColor, pal, function(c)
		d.brushColor = c
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "落笔脉冲倍率", d.brushPulseIntensity, 0, 3, 2, pal, function(v)
		d.brushPulseIntensity = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "落笔脉冲时长(s)", d.brushPulseSeconds, 0, 2, 2, pal, function(v)
		d.brushPulseSeconds = v
		d.isDirty = true
	end)

	ThemeHelper.MakeSectionLabel(self.propScroll, "引导底纹与闪烁特效", pal)
	ThemeHelper.MakeToggleRow(self.propScroll, "显示未激活引导", d.guideEnabled, pal, function(v)
		d.guideEnabled = v
		d.isDirty = true
		self.stage:UpdateTotemDraft(d, self.highlightPart)
	end)
	ThemeHelper.MakeColorRow(self.propScroll, "引导颜色", d.guideColor, pal, function(c)
		d.guideColor = c
		d.isDirty = true
		self.stage:UpdateTotemDraft(d, self.highlightPart)
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "引导透明度", d.guideOpacity, 0, 1, 2, pal, function(v)
		d.guideOpacity = v
		d.isDirty = true
		self.stage:UpdateTotemDraft(d, self.highlightPart)
	end)
	ThemeHelper.MakeToggleRow(self.propScroll, "落笔闪烁开关", d.strokeFlashEnabled, pal, function(v)
		d.strokeFlashEnabled = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "落笔闪烁强度", d.strokeFlashIntensity, 0, 1, 2, pal, function(v)
		d.strokeFlashIntensity = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "落笔闪烁时长(s)", d.strokeFlashSeconds, 0, 2, 2, pal, function(v)
		d.strokeFlashSeconds = v
		d.isDirty = true
	end)
	ThemeHelper.MakeToggleRow(self.propScroll, "完成闪烁开关", d.completionFlashEnabled, pal, function(v)
		d.completionFlashEnabled = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "完成闪烁强度", d.completionFlashIntensity, 0, 1, 2, pal, function(v)
		d.completionFlashIntensity = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "完成闪烁时长(s)", d.completionFlashSeconds, 0, 2, 2, pal, function(v)
		d.completionFlashSeconds = v
		d.isDirty = true
	end)
end

function TotemPanel.new(
	parent: GuiObject,
	pal: ThemeHelper.Palette,
	stage: Stage3D.Controller,
	viewport: ViewportHooks
): Panel
	local root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = parent

	-- 顶部区：左侧缩略图 + 右侧目录列表
	local topBox = Instance.new("Frame")
	topBox.Size = UDim2.new(1, -8, 0, 148)
	topBox.Position = UDim2.fromOffset(4, 4)
	topBox.BackgroundColor3 = pal.panel
	topBox.BorderSizePixel = 0
	topBox.Parent = root
	ThemeHelper.Corner(topBox, 6)
	ThemeHelper.Stroke(topBox, pal.border, 1)

	local thumbImage = Instance.new("ImageLabel")
	thumbImage.Size = UDim2.fromOffset(88, 88)
	thumbImage.Position = UDim2.fromOffset(8, 8)
	thumbImage.BackgroundColor3 = pal.input
	thumbImage.BorderSizePixel = 0
	thumbImage.ScaleType = Enum.ScaleType.Fit
	thumbImage.Parent = topBox
	ThemeHelper.Corner(thumbImage, 4)
	ThemeHelper.Stroke(thumbImage, pal.border, 1)

	local listScroll = Instance.new("ScrollingFrame")
	listScroll.Size = UDim2.new(1, -110, 0, 108)
	listScroll.Position = UDim2.fromOffset(104, 6)
	listScroll.BackgroundTransparency = 1
	listScroll.BorderSizePixel = 0
	listScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	listScroll.ScrollBarThickness = 5
	listScroll.Parent = topBox
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 3)
	listLayout.Parent = listScroll

	local rowBtns = Instance.new("Frame")
	rowBtns.Size = UDim2.new(1, -16, 0, 26)
	rowBtns.Position = UDim2.fromOffset(8, 118)
	rowBtns.BackgroundTransparency = 1
	rowBtns.Parent = topBox
	local rowBtnLayout = Instance.new("UIListLayout")
	rowBtnLayout.FillDirection = Enum.FillDirection.Horizontal
	rowBtnLayout.Padding = UDim.new(0, 4)
	rowBtnLayout.Parent = rowBtns

	local addBtn = ThemeHelper.MakeButton(rowBtns, "+新建", pal.card, pal.text, 24)
	addBtn.Size = UDim2.new(0.19, -3, 0, 24)
	local dupBtn = ThemeHelper.MakeButton(rowBtns, "复制", pal.card, pal.text, 24)
	dupBtn.Size = UDim2.new(0.16, -3, 0, 24)
	local delBtn = ThemeHelper.MakeButton(rowBtns, "删", pal.danger, pal.accentText, 24)
	delBtn.Size = UDim2.new(0.13, -3, 0, 24)
	local saveBtn = ThemeHelper.MakeButton(rowBtns, "💾 保存场景", pal.ok, Color3.new(0, 0, 0), 24)
	saveBtn.Size = UDim2.new(0.32, -3, 0, 24)
	local expBtn = ThemeHelper.MakeButton(rowBtns, "导出", pal.card, pal.text, 24)
	expBtn.Size = UDim2.new(0.20, 0, 0, 24)

	-- 3D 实景控制条
	local ctrlBox = Instance.new("Frame")
	ctrlBox.Size = UDim2.new(1, -8, 0, 62)
	ctrlBox.Position = UDim2.fromOffset(4, 156)
	ctrlBox.BackgroundColor3 = pal.panel
	ctrlBox.BorderSizePixel = 0
	ctrlBox.Parent = root
	ThemeHelper.Corner(ctrlBox, 6)
	ThemeHelper.Stroke(ctrlBox, pal.border, 1)

	local modeRow = Instance.new("Frame")
	modeRow.Size = UDim2.new(1, -12, 0, 26)
	modeRow.Position = UDim2.fromOffset(6, 4)
	modeRow.BackgroundTransparency = 1
	modeRow.Parent = ctrlBox
	local modeLayout = Instance.new("UIListLayout")
	modeLayout.FillDirection = Enum.FillDirection.Horizontal
	modeLayout.Padding = UDim.new(0, 4)
	modeLayout.Parent = modeRow

	local modeFreeBtn = ThemeHelper.MakeButton(modeRow, "👁 自由观察", pal.accent, pal.accentText, 24)
	modeFreeBtn.Size = UDim2.new(0.30, -3, 0, 24)
	local modePaintBtn = ThemeHelper.MakeButton(modeRow, "🖌 3D 试画", pal.card, pal.text, 24)
	modePaintBtn.Size = UDim2.new(0.28, -3, 0, 24)
	local resetStrokeBtn = ThemeHelper.MakeButton(modeRow, "重置", pal.card, pal.text, 24)
	resetStrokeBtn.Size = UDim2.new(0.14, -3, 0, 24)
	local focusCamBtn = ThemeHelper.MakeButton(modeRow, "📷画符视角", pal.card, pal.text, 24)
	focusCamBtn.Size = UDim2.new(0.16, -3, 0, 24)
	local restoreCamBtn = ThemeHelper.MakeButton(modeRow, "↩", pal.card, pal.text, 24)
	restoreCamBtn.Size = UDim2.new(0.12, 0, 0, 24)

	local progRow = Instance.new("Frame")
	progRow.Size = UDim2.new(1, -12, 0, 24)
	progRow.Position = UDim2.fromOffset(6, 33)
	progRow.BackgroundTransparency = 1
	progRow.Parent = ctrlBox
	local progLayout = Instance.new("UIListLayout")
	progLayout.FillDirection = Enum.FillDirection.Horizontal
	progLayout.Padding = UDim.new(0, 4)
	progLayout.Parent = progRow

	local p0Btn = ThemeHelper.MakeButton(progRow, "3D: 0%", pal.card, pal.text, 22)
	p0Btn.Size = UDim2.new(0.23, -3, 0, 22)
	local p50Btn = ThemeHelper.MakeButton(progRow, "3D: 50%", pal.card, pal.text, 22)
	p50Btn.Size = UDim2.new(0.24, -3, 0, 22)
	local p100Btn = ThemeHelper.MakeButton(progRow, "3D: 100%", pal.card, pal.text, 22)
	p100Btn.Size = UDim2.new(0.25, -3, 0, 22)
	local flashBtn = ThemeHelper.MakeButton(progRow, "✨ 闪烁", pal.card, pal.text, 22)
	flashBtn.Size = UDim2.new(0.28, 0, 0, 22)

	-- 部位覆盖率实时明细
	local partStatsLabel = Instance.new("TextLabel")
	partStatsLabel.Size = UDim2.new(1, -8, 0, 46)
	partStatsLabel.Position = UDim2.fromOffset(4, 222)
	partStatsLabel.BackgroundColor3 = pal.panel
	partStatsLabel.BorderSizePixel = 0
	partStatsLabel.Font = Enum.Font.Code
	partStatsLabel.TextSize = 10
	partStatsLabel.TextWrapped = true
	partStatsLabel.TextXAlignment = Enum.TextXAlignment.Left
	partStatsLabel.TextYAlignment = Enum.TextYAlignment.Top
	partStatsLabel.TextColor3 = pal.text
	partStatsLabel.Text = "部位覆盖率：待试画"
	partStatsLabel.Parent = root
	ThemeHelper.Corner(partStatsLabel, 6)
	local statPad = Instance.new("UIPadding")
	statPad.PaddingLeft = UDim.new(0, 6)
	statPad.PaddingTop = UDim.new(0, 4)
	statPad.Parent = partStatsLabel

	local warnLabel = Instance.new("TextLabel")
	warnLabel.Size = UDim2.new(1, -8, 0, 20)
	warnLabel.Position = UDim2.fromOffset(4, 270)
	warnLabel.BackgroundColor3 = pal.warn
	warnLabel.BorderSizePixel = 0
	warnLabel.Font = Enum.Font.GothamBold
	warnLabel.TextSize = 10
	warnLabel.TextColor3 = Color3.new(0, 0, 0)
	warnLabel.Visible = false
	warnLabel.Parent = root
	ThemeHelper.Corner(warnLabel, 4)

	-- 属性检查器
	local propBox = Instance.new("Frame")
	propBox.Size = UDim2.new(1, -8, 1, -318)
	propBox.Position = UDim2.fromOffset(4, 294)
	propBox.BackgroundColor3 = pal.panel
	propBox.BorderSizePixel = 0
	propBox.Parent = root
	ThemeHelper.Corner(propBox, 6)
	ThemeHelper.Stroke(propBox, pal.border, 1)

	local propScroll = Instance.new("ScrollingFrame")
	propScroll.Size = UDim2.new(1, -10, 1, -10)
	propScroll.Position = UDim2.fromOffset(5, 5)
	propScroll.BackgroundTransparency = 1
	propScroll.BorderSizePixel = 0
	propScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	propScroll.ScrollBarThickness = 5
	propScroll.Parent = propBox
	local propLayout = Instance.new("UIListLayout")
	propLayout.Padding = UDim.new(0, 5)
	propLayout.Parent = propScroll

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Size = UDim2.new(1, -8, 0, 20)
	statusLabel.Position = UDim2.new(0, 4, 1, -22)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.TextSize = 11
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.TextColor3 = pal.dimText
	statusLabel.Text = "就绪"
	statusLabel.Parent = root

	local parts = DataBridge.GetBodyParts()
	local bounds = if parts then TotemBaker.ComputeBounds(parts) else nil
	local randomEnabled, defaultId, drafts = DataBridge.LoadTotems()

	local self = setmetatable({
		root = root,
		pal = pal,
		stage = stage,
		viewport = viewport,
		parts = parts,
		bounds = bounds,
		randomEnabled = randomEnabled,
		defaultId = defaultId,
		drafts = drafts,
		selectedIdx = 1,
		previewProgress = 0.5,
		paintMode = false,
		highlightPart = nil,
		sourceCache = {},
		listScroll = listScroll,
		propScroll = propScroll,
		thumbImage = thumbImage,
		thumbEditable = nil,
		partStatsLabel = partStatsLabel,
		statusLabel = statusLabel,
		warnLabel = warnLabel,
		modeFreeBtn = modeFreeBtn,
		modePaintBtn = modePaintBtn,
	}, TotemPanel)

	modeFreeBtn.MouseButton1Click:Connect(function()
		SetPaintMode(self, false)
	end)
	modePaintBtn.MouseButton1Click:Connect(function()
		SetPaintMode(self, true)
	end)
	resetStrokeBtn.MouseButton1Click:Connect(function()
		self.stage:ResetTotemStroke()
		self.highlightPart = nil
		RefreshPartStats(self)
	end)
	focusCamBtn.MouseButton1Click:Connect(function()
		self.stage:FocusTableCamera()
	end)
	restoreCamBtn.MouseButton1Click:Connect(function()
		self.stage:RestoreCamera()
	end)

	p0Btn.MouseButton1Click:Connect(function()
		if self.paintMode then SetPaintMode(self, false) end
		self.previewProgress = 0
		self.stage:ApplyTotemWave(0, 0)
	end)
	p50Btn.MouseButton1Click:Connect(function()
		if self.paintMode then SetPaintMode(self, false) end
		self.previewProgress = 0.5
		self.stage:ApplyTotemWave(0.5, 0)
	end)
	p100Btn.MouseButton1Click:Connect(function()
		if self.paintMode then SetPaintMode(self, false) end
		self.previewProgress = 1
		self.stage:ApplyTotemWave(1, 0)
	end)
	flashBtn.MouseButton1Click:Connect(function()
		if self.paintMode then SetPaintMode(self, false) end
		self.previewProgress = 1
		task.spawn(function()
			for step = 10, 0, -1 do
				if not self.root.Visible then break end
				self.stage:ApplyTotemWave(1, step / 10)
				task.wait(0.035)
			end
		end)
	end)

	addBtn.MouseButton1Click:Connect(function()
		local idx = #self.drafts + 1
		local base = self.drafts[1]
		table.insert(self.drafts, {
			id = "CustomTotem_" .. tostring(idx),
			enabled = true,
			maskTextureUri = "",
			sourceType = "FrontProjection",
			completeThreshold = 0.9,
			partMinCoverage = 0.85,
			brushColor = Color3.fromRGB(198, 107, 255),
			brushPulseIntensity = 1,
			brushPulseSeconds = 0.18,
			guideEnabled = true,
			guideColor = Color3.fromRGB(226, 192, 243),
			guideOpacity = 0.4,
			strokeFlashEnabled = true,
			strokeFlashIntensity = 0.42,
			strokeFlashSeconds = 0.22,
			completionFlashEnabled = true,
			completionFlashIntensity = 1,
			completionFlashSeconds = 0.35,
			strokeSoundEnabled = true,
			strokeSoundName = "PaintStroke",
			completionSoundEnabled = true,
			completionSoundName = "PaintComplete",
			gridSize = 96,
			minX = if base then base.minX else -2.679624,
			maxX = if base then base.maxX else 2.679624,
			minY = if base then base.minY else -3.352837,
			maxY = if base then base.maxY else 2.006411,
			chestX = 0,
			chestY = 0.05,
			maxRadius = if base then base.maxRadius else 3.365522,
			totalCells = 0,
			bitsB64 = "",
			partCells = {},
			isDirty = true,
		})
		self.selectedIdx = #self.drafts
		self:SelectCurrent()
	end)

	dupBtn.MouseButton1Click:Connect(function()
		local cur = self.drafts[self.selectedIdx]
		if not cur then return end
		local copy = table.clone(cur)
		copy.id = cur.id .. "_Copy"
		copy.partCells = table.clone(cur.partCells)
		copy.isDirty = true
		table.insert(self.drafts, copy)
		self.selectedIdx = #self.drafts
		self:SelectCurrent()
	end)

	delBtn.MouseButton1Click:Connect(function()
		if #self.drafts <= 1 then
			self.statusLabel.Text = "至少保留 1 个图腾条目"
			return
		end
		table.remove(self.drafts, self.selectedIdx)
		self.selectedIdx = math.clamp(self.selectedIdx, 1, #self.drafts)
		self:SelectCurrent()
	end)

	saveBtn.MouseButton1Click:Connect(function()
		DataBridge.SaveTotems(self.randomEnabled, self.defaultId, self.drafts)
		RefreshList(self)
		self.statusLabel.Text = "✅ 已写入 ReplicatedStorage.RuneStudioData/Totems"
	end)

	expBtn.MouseButton1Click:Connect(function()
		local d = self.drafts[self.selectedIdx]
		if d then
			ThemeHelper.ShowExportModal(self.root, "导出白膜符文配置 - " .. d.id, DataBridge.ExportTotemSnippet(d), pal)
		end
	end)

	return self
end

function TotemPanel.SelectCurrent(self: Panel): ()
	RefreshList(self)
	RebuildInspector(self)
	local d = self.drafts[self.selectedIdx]
	if d then
		LoadTextureAndBake(self, d, false)
	end
end

function TotemPanel.Activate(self: Panel, autoFocus: boolean?): ()
	self.root.Visible = true
	RefreshModeButtons(self)
	self:SelectCurrent()
	if autoFocus then
		self.stage:FocusTableCamera()
	end
end

function TotemPanel.Deactivate(self: Panel): ()
	if self.paintMode then
		SetPaintMode(self, false)
	end
	self.root.Visible = false
end

function TotemPanel.Destroy(self: Panel): ()
	if self.paintMode then
		self.viewport.SetActive(false, nil, nil)
	end
	if self.thumbEditable then
		self.thumbEditable:Destroy()
		self.thumbEditable = nil
	end
end

return TotemPanel
