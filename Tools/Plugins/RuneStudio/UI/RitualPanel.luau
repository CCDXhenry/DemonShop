-- 墙面阵法 3D 实景调试侧边栏面板：挂接地下室真实阵法墙、3D 点选扩散源头、3D 试擦验证与逐墙指定模板
--!strict
local AssetService = game:GetService("AssetService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Selection = game:GetService("Selection")
local StudioService = game:GetService("StudioService")

local Base64 = require(script.Parent.Parent.Core.Base64)
local DataBridge = require(script.Parent.Parent.Core.DataBridge)
local RitualBaker = require(script.Parent.Parent.Core.RitualBaker)
local Stage3D = require(script.Parent.Parent.Preview.Stage3D)
local ThemeHelper = require(script.Parent.ThemeHelper)

local RitualPanel = {}
RitualPanel.__index = RitualPanel

export type ViewportHooks = {
	SetActive: (enabled: boolean, onPointer: ((Vector3, Vector3, boolean, boolean) -> ())?, onRelease: (() -> ())?) -> (),
}

type CachedTexture = {
	rawPixels: buffer,
	rawW: number,
	rawH: number,
	baked: RitualBaker.BakedSigilResult,
}

export type Panel = typeof(setmetatable({} :: {
	root: Frame,
	pal: ThemeHelper.Palette,
	stage: Stage3D.Controller,
	viewport: ViewportHooks,
	walls: { DataBridge.RitualWallInfo },
	selectedWallIdx: number,
	defaultId: string,
	drafts: { DataBridge.RitualDraft },
	selectedIdx: number,
	interactMode: "Free" | "Seed" | "Erase",
	showSeeds: boolean,
	previewProgress: number,
	playingAnim: boolean,
	cache: { [string]: CachedTexture },
	listScroll: ScrollingFrame,
	propScroll: ScrollingFrame,
	thumbImage: ImageLabel,
	thumbEditable: EditableImage?,
	wallBtn: TextButton,
	modeFreeBtn: TextButton,
	modeSeedBtn: TextButton,
	modeEraseBtn: TextButton,
	statsLabel: TextLabel,
	statusLabel: TextLabel,
	warnLabel: TextLabel,
}, RitualPanel))

local function DraftToBakedFallback(d: DataBridge.RitualDraft): RitualBaker.BakedSigilResult
	local cellMap = if d.cellMapB64 ~= ""
		then Base64.Decode(d.cellMapB64, d.gridSize * d.gridSize)
		else buffer.create(96 * 96)
	local spreadMap = if d.spreadMapB64 ~= ""
		then Base64.Decode(d.spreadMapB64, d.gridSize * d.gridSize)
		else buffer.create(96 * 96)
	local microMap = if d.microMapB64 ~= ""
		then Base64.Decode(d.microMapB64, d.microGridSize * d.microGridSize * 2)
		else buffer.create(64 * 64 * 2)
	local microCoords = if d.microCoordsB64 ~= ""
		then Base64.Decode(d.microCoordsB64, math.max(1, d.microTotal) * 2)
		else buffer.create(2)
	local preview = buffer.create(256 * 256 * 4)
	for y = 0, 255 do
		local gy = math.clamp(math.floor((y + 0.5) * d.microGridSize / 256), 0, d.microGridSize - 1)
		for x = 0, 255 do
			local gx = math.clamp(math.floor((x + 0.5) * d.microGridSize / 256), 0, d.microGridSize - 1)
			local mid = buffer.readu16(microMap, (gy * d.microGridSize + gx) * 2)
			if mid > 0 then
				local off = (y * 256 + x) * 4
				buffer.writeu8(preview, off, 235)
				buffer.writeu8(preview, off + 1, 36)
				buffer.writeu8(preview, off + 2, 36)
				buffer.writeu8(preview, off + 3, 225)
			end
		end
	end
	return {
		gridSize = d.gridSize,
		totalCells = d.totalCells,
		seedCellIds = d.seedCellIds,
		cellMap = cellMap,
		spreadMap = spreadMap,
		cellMapB64 = d.cellMapB64,
		spreadMapB64 = d.spreadMapB64,
		cells = d.cells,
		microGridSize = d.microGridSize,
		microTotal = d.microTotal,
		microSeedIds = d.microSeedIds,
		microMap = microMap,
		microCoords = microCoords,
		microMapB64 = d.microMapB64,
		microCoordsB64 = d.microCoordsB64,
		seedsUV = d.seedsUV,
		previewSize = 256,
		previewPixels = preview,
	}
end

local function UpdateThumbnail(self: Panel, pixels256: buffer): ()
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
		local sy = math.clamp(math.floor((y + 0.5) * 256 / 96), 0, 255)
		local row = y * 96
		for x = 0, 95 do
			local sx = math.clamp(math.floor((x + 0.5) * 256 / 96), 0, 255)
			buffer.writeu32(out, (row + x) * 4, buffer.readu32(pixels256, (sy * 256 + sx) * 4))
		end
	end
	pcall(function()
		ed:WritePixelsBuffer(Vector2.zero, Vector2.new(96, 96), out)
	end)
end

local function RefreshModeButtons(self: Panel): ()
	self.modeFreeBtn.BackgroundColor3 = if self.interactMode == "Free" then self.pal.accent else self.pal.card
	self.modeFreeBtn.TextColor3 = if self.interactMode == "Free" then self.pal.accentText else self.pal.text
	self.modeSeedBtn.BackgroundColor3 = if self.interactMode == "Seed" then self.pal.accent else self.pal.card
	self.modeSeedBtn.TextColor3 = if self.interactMode == "Seed" then self.pal.accentText else self.pal.text
	self.modeEraseBtn.BackgroundColor3 = if self.interactMode == "Erase" then self.pal.accent else self.pal.card
	self.modeEraseBtn.TextColor3 = if self.interactMode == "Erase" then self.pal.accentText else self.pal.text
end

local function RefreshWallButton(self: Panel): ()
	local wall = self.walls[self.selectedWallIdx]
	if wall then
		local assigned = wall.model:GetAttribute("RitualTemplateId")
		local tag = if typeof(assigned) == "string" and assigned ~= "" then " (" .. assigned .. ")" else " (随机)"
		self.wallBtn.Text = "🧱 墙面: " .. wall.id .. tag
	else
		self.wallBtn.Text = "⚠ 未找到 RitualWalls"
	end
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
		local defTag = if d.id == self.defaultId then " [默认]" else ""
		local dirty = if d.isDirty then " *" else ""
		local btn = ThemeHelper.MakeButton(
			self.listScroll,
			prefix .. d.label .. defTag .. dirty,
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
	local cached = self.cache[d.id .. "|" .. d.textureUri]
	local baked = if cached then cached.baked else DraftToBakedFallback(d)
	UpdateThumbnail(self, baked.previewPixels)
	local wall = self.walls[self.selectedWallIdx]
	local ok, err = self.stage:ShowWallRitual(wall, baked.previewPixels, baked, d, self.previewProgress, self.showSeeds)
	if not ok and err then
		self.statusLabel.Text = "3D 实景提示: " .. err
	end
end

local function RebakeFromPixels(self: Panel, d: DataBridge.RitualDraft, raw: buffer, w: number, h: number, autoSeeds: boolean): ()
	local customSeeds = if autoSeeds then nil else d.seedsUV
	local baked = RitualBaker.Bake(raw, w, h, customSeeds, 256)
	d.gridSize = baked.gridSize
	d.totalCells = baked.totalCells
	d.seedCellIds = baked.seedCellIds
	d.cellMapB64 = baked.cellMapB64
	d.spreadMapB64 = baked.spreadMapB64
	d.cells = baked.cells
	d.microGridSize = baked.microGridSize
	d.microTotal = baked.microTotal
	d.microSeedIds = baked.microSeedIds
	d.microMapB64 = baked.microMapB64
	d.microCoordsB64 = baked.microCoordsB64
	d.seedsUV = baked.seedsUV
	d.isDirty = true

	self.cache[d.id .. "|" .. d.textureUri] = {
		rawPixels = raw,
		rawW = w,
		rawH = h,
		baked = baked,
	}
	self.statusLabel.Text = string.format("阵法烘焙完成: %s（%d 微格 / %d 源头）", d.id, d.microTotal, #d.seedsUV)
	RefreshList(self)
	SyncStage(self)
end

local function LoadTexture(self: Panel, d: DataBridge.RitualDraft, forceBake: boolean, autoSeeds: boolean): ()
	local uri = d.textureUri
	if uri == "" then
		SyncStage(self)
		return
	end
	local isTemp = string.sub(uri, 1, 13) ~= "rbxassetid://"
	self.warnLabel.Visible = isTemp
	if isTemp then
		self.warnLabel.Text = "⚠ 本地临时预览图，定稿请上传并改填正式 rbxassetid://"
	end

	local key = d.id .. "|" .. uri
	local cached = self.cache[key]
	if cached and not forceBake then
		SyncStage(self)
		return
	end
	if cached and forceBake then
		RebakeFromPixels(self, d, cached.rawPixels, cached.rawW, cached.rawH, autoSeeds)
		return
	end

	self.statusLabel.Text = "正在加载并投射到 3D 墙面: " .. d.id .. " ..."
	task.spawn(function()
		local ok, img = pcall(function(): EditableImage
			return AssetService:CreateEditableImageAsync(Content.fromUri(uri))
		end)
		if not ok or not img then
			self.statusLabel.Text = "贴图加载失败（回退缓存拓扑）"
			SyncStage(self)
			return
		end
		local w, h = img.Size.X, img.Size.Y
		local raw = img:ReadPixelsBuffer(Vector2.zero, img.Size)
		img:Destroy()

		if forceBake or d.microTotal <= 0 then
			RebakeFromPixels(self, d, raw, w, h, autoSeeds)
		else
			local baked = DraftToBakedFallback(d)
			baked.previewPixels = RitualBaker.Bake(raw, w, h, d.seedsUV, 256).previewPixels
			self.cache[key] = {
				rawPixels = raw,
				rawW = w,
				rawH = h,
				baked = baked,
			}
			self.statusLabel.Text = string.format("3D 墙面就绪: %s（%d 微格）", d.id, d.microTotal)
			if self.drafts[self.selectedIdx] == d then
				SyncStage(self)
			end
		end
	end)
end

local function SetInteractMode(self: Panel, mode: "Free" | "Seed" | "Erase"): ()
	self.interactMode = mode
	RefreshModeButtons(self)
	if mode == "Free" then
		self.viewport.SetActive(false, nil, nil)
		self.stage:SetWallMode("Preview", self.showSeeds)
		self.statsLabel.Text = "自由观察模式：拖动右侧滑条或播放蔓延观察 3D 墙面效果"
	elseif mode == "Seed" then
		self.playingAnim = false
		self.stage:SetWallMode("Preview", true)
		self.statsLabel.Text = "3D 源头编辑：左键点击墙面添加/移动最近扩散源头，右键删除源头"
		self.viewport.SetActive(true, function(origin, dir, isDown, isRight)
			if not isDown and not isRight then
				return
			end
			local uv = self.stage:RaycastWallSigilUV(origin, dir)
			local d = self.drafts[self.selectedIdx]
			if not uv or not d then
				return
			end
			local nearestIdx: number? = nil
			local nearestDist = math.huge
			for i, s in d.seedsUV do
				local dist = (s - uv).Magnitude
				if dist < nearestDist then
					nearestDist = dist
					nearestIdx = i
				end
			end
			if isRight then
				if nearestIdx and nearestDist < 0.10 and #d.seedsUV > 1 then
					table.remove(d.seedsUV, nearestIdx)
					d.isDirty = true
					LoadTexture(self, d, true, false)
				end
			else
				if nearestIdx and nearestDist < 0.08 then
					d.seedsUV[nearestIdx] = uv
				elseif #d.seedsUV < 8 then
					table.insert(d.seedsUV, uv)
				end
				d.isDirty = true
				LoadTexture(self, d, true, false)
			end
		end, function()
			self.interactMode = "Free"
			RefreshModeButtons(self)
		end)
	else
		self.playingAnim = false
		local pct = self.stage:ResetWallErase(0.6)
		self.stage:SetWallMode("Erase", self.showSeeds)
		self.statsLabel.Text = string.format("3D 试擦模式：按住左键直接在墙面擦除（剩余 %.1f%%）", pct * 100)
		self.viewport.SetActive(true, function(origin, dir, isDown, _isRight)
			if not isDown then
				return
			end
			local hitAny, remainPct, cleared, hint = self.stage:EraseWallAtRay(origin, dir)
			if hitAny then
				self.statsLabel.Text = string.format(
					"3D 试擦剩余: %.1f%% %s",
					remainPct * 100,
					if cleared then "✅ 已触发自动净化收尾!" elseif hint then "⚡ 残留提示" else ""
				)
			end
		end, function()
			self.interactMode = "Free"
			RefreshModeButtons(self)
			self.stage:SetWallMode("Preview", self.showSeeds)
		end)
	end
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

	ThemeHelper.MakeSectionLabel(self.propScroll, "阵法身份与墙面应用", pal)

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
		local nextId = string.lower(string.gsub(idBox.Text, "[^%w%-]", "-"))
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

	local lblBox = Instance.new("TextBox")
	lblBox.Size = UDim2.new(1, 0, 0, 24)
	lblBox.BackgroundColor3 = pal.input
	lblBox.BorderSizePixel = 0
	lblBox.Font = Enum.Font.Gotham
	lblBox.TextSize = 11
	lblBox.TextColor3 = pal.text
	lblBox.ClearTextOnFocus = false
	lblBox.Text = d.label
	lblBox.Parent = self.propScroll
	ThemeHelper.Corner(lblBox, 4)
	ThemeHelper.Stroke(lblBox, pal.border, 1)
	lblBox.FocusLost:Connect(function()
		if lblBox.Text ~= "" and lblBox.Text ~= d.label then
			d.label = lblBox.Text
			d.isDirty = true
			RefreshList(self)
		end
	end)

	ThemeHelper.MakeToggleRow(self.propScroll, "启用随机抽取 (Enabled)", d.enabled, pal, function(v)
		d.enabled = v
		d.isDirty = true
		RefreshList(self)
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "抽取权重 (Weight)", d.weight, 0, 1000, 1, pal, function(v)
		d.weight = v
		d.isDirty = true
	end)

	local defBtn = ThemeHelper.MakeButton(
		self.propScroll,
		if self.defaultId == d.id then "★ 当前已是默认阵法" else "设为全局默认阵法",
		if self.defaultId == d.id then pal.ok else pal.card,
		if self.defaultId == d.id then Color3.new(0, 0, 0) else pal.text,
		24
	)
	defBtn.MouseButton1Click:Connect(function()
		self.defaultId = d.id
		RefreshList(self)
		RebuildInspector(self)
	end)

	local applyWallBtn = ThemeHelper.MakeButton(self.propScroll, "📌 应用到当前预览墙面 (支持 Ctrl+Z)", pal.card, pal.text, 24)
	applyWallBtn.MouseButton1Click:Connect(function()
		local wall = self.walls[self.selectedWallIdx]
		if not wall then
			local sel = Selection:Get()
			if #sel == 1 and sel[1]:IsA("Model") and sel[1]:FindFirstChild("WallSurface") then
				wall = { id = sel[1].Name, model = sel[1] :: Model, surface = sel[1]:FindFirstChild("WallSurface") :: BasePart, cameraMarker = nil }
			end
		end
		if not wall then
			self.statusLabel.Text = "⚠ 未找到可用阵法墙"
			return
		end
		ChangeHistoryService:SetWaypoint("Apply Wall Ritual Template")
		wall.model:SetAttribute("RitualTemplateId", d.id)
		ChangeHistoryService:SetWaypoint("Apply Wall Ritual Template Done")
		RefreshWallButton(self)
		self.statusLabel.Text = string.format("✅ 已将 %s 指定为 %s", wall.id, d.id)
	end)

	local clearWallBtn = ThemeHelper.MakeButton(self.propScroll, "🧹 清除当前墙面指定（恢复随机）", pal.card, pal.dimText, 22)
	clearWallBtn.MouseButton1Click:Connect(function()
		local wall = self.walls[self.selectedWallIdx]
		if not wall then return end
		ChangeHistoryService:SetWaypoint("Clear Wall Ritual Template")
		wall.model:SetAttribute("RitualTemplateId", nil)
		ChangeHistoryService:SetWaypoint("Clear Wall Ritual Template Done")
		RefreshWallButton(self)
		self.statusLabel.Text = string.format("✅ 已清除 %s 的指定模板", wall.id)
	end)

	ThemeHelper.MakeSectionLabel(self.propScroll, "阵法贴图与烘焙", pal)

	local uriBox = Instance.new("TextBox")
	uriBox.Size = UDim2.new(1, 0, 0, 24)
	uriBox.BackgroundColor3 = pal.input
	uriBox.BorderSizePixel = 0
	uriBox.Font = Enum.Font.Code
	uriBox.TextSize = 11
	uriBox.TextColor3 = pal.text
	uriBox.ClearTextOnFocus = false
	uriBox.PlaceholderText = "rbxassetid://..."
	uriBox.Text = d.textureUri
	uriBox.Parent = self.propScroll
	ThemeHelper.Corner(uriBox, 4)
	ThemeHelper.Stroke(uriBox, pal.border, 1)
	uriBox.FocusLost:Connect(function()
		local val = string.gsub(uriBox.Text, "%s+", "")
		if val ~= "" and val ~= d.textureUri then
			if tonumber(val) then
				val = "rbxassetid://" .. val
			end
			d.textureUri = val
			d.isDirty = true
			uriBox.Text = val
			LoadTexture(self, d, true, true)
		end
	end)

	local pickBtn = ThemeHelper.MakeButton(self.propScroll, "📂 选本地 PNG 实时预览", pal.accent, pal.accentText, 26)
	pickBtn.MouseButton1Click:Connect(function()
		local ok, file = pcall(function(): File?
			return StudioService:PromptImportFile({ "png" })
		end)
		if ok and file then
			d.textureUri = file:GetTemporaryId()
			d.isDirty = true
			uriBox.Text = d.textureUri
			LoadTexture(self, d, true, true)
		elseif not ok then
			self.statusLabel.Text = "打开文件选择器失败（需激活 Studio 窗口）"
		end
	end)

	local autoSeedBtn = ThemeHelper.MakeButton(self.propScroll, "✨ 自动探测源头并重烘", pal.card, pal.text, 24)
	autoSeedBtn.MouseButton1Click:Connect(function()
		LoadTexture(self, d, true, true)
	end)

	ThemeHelper.MakeSectionLabel(self.propScroll, "视觉配色", pal)
	ThemeHelper.MakeColorRow(self.propScroll, "主发光色 (Glow)", d.glowColor, pal, function(c)
		d.glowColor = c
		d.isDirty = true
		self.stage:RenderWall()
	end)
	ThemeHelper.MakeColorRow(self.propScroll, "中心芯光 (Core)", d.coreColor, pal, function(c)
		d.coreColor = c
		d.isDirty = true
		self.stage:RenderWall()
	end)
	ThemeHelper.MakeColorRow(self.propScroll, "焦痕底衬 (Scorch)", d.scorchColor, pal, function(c)
		d.scorchColor = c
		d.isDirty = true
		self.stage:RenderWall()
	end)

	ThemeHelper.MakeSectionLabel(self.propScroll, "擦除与生长数值", pal)
	ThemeHelper.MakeNumberRow(self.propScroll, "擦除笔刷半径 (UV)", d.brushRadiusUV, 0.01, 0.25, 3, pal, function(v)
		d.brushRadiusUV = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "满生长时长 (秒)", d.fullGrowSeconds, 5, 300, 1, pal, function(v)
		d.fullGrowSeconds = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "初始点亮比例", d.initialLitRatio, 0.01, 0.8, 3, pal, function(v)
		d.initialLitRatio = v
		d.isDirty = true
	end)
	ThemeHelper.MakeNumberRow(self.propScroll, "收尾自动净化比例", d.clearToleranceRatio, 0.001, 0.2, 3, pal, function(v)
		d.clearToleranceRatio = v
		d.isDirty = true
	end)
end

function RitualPanel.new(
	parent: GuiObject,
	pal: ThemeHelper.Palette,
	stage: Stage3D.Controller,
	viewport: ViewportHooks
): Panel
	local root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = parent

	-- 顶部区：缩略图 + 阵法列表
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

	-- 墙面切换 + 3D 交互控制条
	local ctrlBox = Instance.new("Frame")
	ctrlBox.Size = UDim2.new(1, -8, 0, 92)
	ctrlBox.Position = UDim2.fromOffset(4, 156)
	ctrlBox.BackgroundColor3 = pal.panel
	ctrlBox.BorderSizePixel = 0
	ctrlBox.Parent = root
	ThemeHelper.Corner(ctrlBox, 6)
	ThemeHelper.Stroke(ctrlBox, pal.border, 1)

	local wallRow = Instance.new("Frame")
	wallRow.Size = UDim2.new(1, -12, 0, 26)
	wallRow.Position = UDim2.fromOffset(6, 4)
	wallRow.BackgroundTransparency = 1
	wallRow.Parent = ctrlBox
	local wallLayout = Instance.new("UIListLayout")
	wallLayout.FillDirection = Enum.FillDirection.Horizontal
	wallLayout.Padding = UDim.new(0, 4)
	wallLayout.Parent = wallRow

	local wallBtn = ThemeHelper.MakeButton(wallRow, "🧱 墙面: ...", pal.card, pal.text, 24)
	wallBtn.Size = UDim2.new(0.62, -3, 0, 24)
	local focusWallBtn = ThemeHelper.MakeButton(wallRow, "📷 墙面视角", pal.card, pal.text, 24)
	focusWallBtn.Size = UDim2.new(0.26, -3, 0, 24)
	local restoreCamBtn = ThemeHelper.MakeButton(wallRow, "↩", pal.card, pal.text, 24)
	restoreCamBtn.Size = UDim2.new(0.12, 0, 0, 24)

	local modeRow = Instance.new("Frame")
	modeRow.Size = UDim2.new(1, -12, 0, 26)
	modeRow.Position = UDim2.fromOffset(6, 33)
	modeRow.BackgroundTransparency = 1
	modeRow.Parent = ctrlBox
	local modeLayout = Instance.new("UIListLayout")
	modeLayout.FillDirection = Enum.FillDirection.Horizontal
	modeLayout.Padding = UDim.new(0, 4)
	modeLayout.Parent = modeRow

	local modeFreeBtn = ThemeHelper.MakeButton(modeRow, "👁 自由观察", pal.accent, pal.accentText, 24)
	modeFreeBtn.Size = UDim2.new(0.32, -3, 0, 24)
	local modeSeedBtn = ThemeHelper.MakeButton(modeRow, "📍 点选源头", pal.card, pal.text, 24)
	modeSeedBtn.Size = UDim2.new(0.34, -3, 0, 24)
	local modeEraseBtn = ThemeHelper.MakeButton(modeRow, "🖌 3D 试擦", pal.card, pal.text, 24)
	modeEraseBtn.Size = UDim2.new(0.34, 0, 0, 24)

	local progRow = Instance.new("Frame")
	progRow.Size = UDim2.new(1, -12, 0, 24)
	progRow.Position = UDim2.fromOffset(6, 62)
	progRow.BackgroundTransparency = 1
	progRow.Parent = ctrlBox
	local progLayout = Instance.new("UIListLayout")
	progLayout.FillDirection = Enum.FillDirection.Horizontal
	progLayout.Padding = UDim.new(0, 4)
	progLayout.Parent = progRow

	local p10Btn = ThemeHelper.MakeButton(progRow, "10%", pal.card, pal.text, 22)
	p10Btn.Size = UDim2.new(0.17, -3, 0, 22)
	local p50Btn = ThemeHelper.MakeButton(progRow, "50%", pal.card, pal.text, 22)
	p50Btn.Size = UDim2.new(0.17, -3, 0, 22)
	local p100Btn = ThemeHelper.MakeButton(progRow, "100%", pal.card, pal.text, 22)
	p100Btn.Size = UDim2.new(0.18, -3, 0, 22)
	local playBtn = ThemeHelper.MakeButton(progRow, "▶ 蔓延", pal.card, pal.text, 22)
	playBtn.Size = UDim2.new(0.24, -3, 0, 22)
	local pinToggleBtn = ThemeHelper.MakeButton(progRow, "源头球:开", pal.card, pal.text, 22)
	pinToggleBtn.Size = UDim2.new(0.24, 0, 0, 22)

	local statsLabel = Instance.new("TextLabel")
	statsLabel.Size = UDim2.new(1, -8, 0, 26)
	statsLabel.Position = UDim2.fromOffset(4, 252)
	statsLabel.BackgroundColor3 = pal.panel
	statsLabel.BorderSizePixel = 0
	statsLabel.Font = Enum.Font.Code
	statsLabel.TextSize = 10
	statsLabel.TextWrapped = true
	statsLabel.TextXAlignment = Enum.TextXAlignment.Left
	statsLabel.TextColor3 = pal.text
	statsLabel.Text = "自由观察模式"
	statsLabel.Parent = root
	ThemeHelper.Corner(statsLabel, 6)
	local stPad = Instance.new("UIPadding")
	stPad.PaddingLeft = UDim.new(0, 6)
	stPad.Parent = statsLabel

	local warnLabel = Instance.new("TextLabel")
	warnLabel.Size = UDim2.new(1, -8, 0, 20)
	warnLabel.Position = UDim2.fromOffset(4, 280)
	warnLabel.BackgroundColor3 = pal.warn
	warnLabel.BorderSizePixel = 0
	warnLabel.Font = Enum.Font.GothamBold
	warnLabel.TextSize = 10
	warnLabel.TextColor3 = Color3.new(0, 0, 0)
	warnLabel.Visible = false
	warnLabel.Parent = root
	ThemeHelper.Corner(warnLabel, 4)

	local propBox = Instance.new("Frame")
	propBox.Size = UDim2.new(1, -8, 1, -328)
	propBox.Position = UDim2.fromOffset(4, 304)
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

	local defaultId, drafts = DataBridge.LoadWallRituals()
	local walls = DataBridge.GetRitualWalls()

	local self = setmetatable({
		root = root,
		pal = pal,
		stage = stage,
		viewport = viewport,
		walls = walls,
		selectedWallIdx = 1,
		defaultId = defaultId,
		drafts = drafts,
		selectedIdx = 1,
		interactMode = "Free" :: "Free" | "Seed" | "Erase",
		showSeeds = true,
		previewProgress = 0.5,
		playingAnim = false,
		cache = {},
		listScroll = listScroll,
		propScroll = propScroll,
		thumbImage = thumbImage,
		thumbEditable = nil,
		wallBtn = wallBtn,
		modeFreeBtn = modeFreeBtn,
		modeSeedBtn = modeSeedBtn,
		modeEraseBtn = modeEraseBtn,
		statsLabel = statsLabel,
		statusLabel = statusLabel,
		warnLabel = warnLabel,
	}, RitualPanel)

	wallBtn.MouseButton1Click:Connect(function()
		self.walls = DataBridge.GetRitualWalls()
		if #self.walls > 0 then
			self.selectedWallIdx = (self.selectedWallIdx % #self.walls) + 1
		end
		RefreshWallButton(self)
		SyncStage(self)
		self.stage:FocusWallCamera(self.walls[self.selectedWallIdx])
	end)
	focusWallBtn.MouseButton1Click:Connect(function()
		self.stage:FocusWallCamera(self.walls[self.selectedWallIdx])
	end)
	restoreCamBtn.MouseButton1Click:Connect(function()
		self.stage:RestoreCamera()
	end)

	modeFreeBtn.MouseButton1Click:Connect(function() SetInteractMode(self, "Free") end)
	modeSeedBtn.MouseButton1Click:Connect(function() SetInteractMode(self, "Seed") end)
	modeEraseBtn.MouseButton1Click:Connect(function() SetInteractMode(self, "Erase") end)

	pinToggleBtn.MouseButton1Click:Connect(function()
		self.showSeeds = not self.showSeeds
		pinToggleBtn.Text = if self.showSeeds then "源头球:开" else "源头球:关"
		self.stage:SetWallMode(if self.interactMode == "Erase" then "Erase" else "Preview", self.showSeeds)
	end)

	p10Btn.MouseButton1Click:Connect(function()
		self.playingAnim = false
		if self.interactMode == "Erase" then SetInteractMode(self, "Free") end
		self.previewProgress = 0.1
		SyncStage(self)
	end)
	p50Btn.MouseButton1Click:Connect(function()
		self.playingAnim = false
		if self.interactMode == "Erase" then SetInteractMode(self, "Free") end
		self.previewProgress = 0.5
		SyncStage(self)
	end)
	p100Btn.MouseButton1Click:Connect(function()
		self.playingAnim = false
		if self.interactMode == "Erase" then SetInteractMode(self, "Free") end
		self.previewProgress = 1.0
		SyncStage(self)
	end)
	playBtn.MouseButton1Click:Connect(function()
		if self.interactMode == "Erase" then SetInteractMode(self, "Free") end
		self.playingAnim = not self.playingAnim
		if not self.playingAnim then return end
		task.spawn(function()
			local p = 0
			while self.playingAnim and self.root.Visible do
				p += 0.025
				if p > 1 then p = 0 end
				self.previewProgress = p
				SyncStage(self)
				task.wait(0.05)
			end
		end)
	end)

	addBtn.MouseButton1Click:Connect(function()
		local idx = #self.drafts + 1
		local tpl = self.drafts[1]
		table.insert(self.drafts, {
			id = "custom-ritual-" .. tostring(idx),
			label = "自定义阵法 " .. tostring(idx),
			enabled = true,
			weight = 10,
			textureUri = "",
			glowColor = Color3.fromRGB(232, 14, 18),
			coreColor = Color3.fromRGB(255, 220, 210),
			scorchColor = Color3.fromRGB(10, 2, 4),
			brushRadiusUV = if tpl then tpl.brushRadiusUV else 0.042,
			fullGrowSeconds = if tpl then tpl.fullGrowSeconds else 60,
			initialLitRatio = if tpl then tpl.initialLitRatio else 0.05,
			clearToleranceRatio = if tpl then tpl.clearToleranceRatio else 0.015,
			seedsUV = { Vector2.new(0.5, 0.15), Vector2.new(0.85, 0.7), Vector2.new(0.15, 0.7), Vector2.new(0.5, 0.85) },
			gridSize = 96,
			totalCells = 0,
			seedCellIds = { 1 },
			cellMapB64 = "",
			spreadMapB64 = "",
			cells = {},
			microGridSize = 64,
			microTotal = 0,
			microSeedIds = { 1 },
			microMapB64 = "",
			microCoordsB64 = "",
			isDirty = true,
		})
		self.selectedIdx = #self.drafts
		self:SelectCurrent()
	end)

	dupBtn.MouseButton1Click:Connect(function()
		local cur = self.drafts[self.selectedIdx]
		if not cur then return end
		local copy = table.clone(cur)
		copy.id = cur.id .. "-copy"
		copy.label = cur.label .. " 副本"
		copy.seedsUV = table.clone(cur.seedsUV)
		copy.seedCellIds = table.clone(cur.seedCellIds)
		copy.microSeedIds = table.clone(cur.microSeedIds)
		copy.cells = table.clone(cur.cells)
		copy.isDirty = true
		table.insert(self.drafts, copy)
		self.selectedIdx = #self.drafts
		self:SelectCurrent()
	end)

	delBtn.MouseButton1Click:Connect(function()
		if #self.drafts <= 1 then
			self.statusLabel.Text = "至少保留 1 套墙面阵法"
			return
		end
		table.remove(self.drafts, self.selectedIdx)
		self.selectedIdx = math.clamp(self.selectedIdx, 1, #self.drafts)
		self:SelectCurrent()
	end)

	saveBtn.MouseButton1Click:Connect(function()
		DataBridge.SaveWallRituals(self.defaultId, self.drafts)
		RefreshList(self)
		self.statusLabel.Text = "✅ 已写入 ReplicatedStorage.RuneStudioData/WallRituals"
	end)

	expBtn.MouseButton1Click:Connect(function()
		local d = self.drafts[self.selectedIdx]
		if d then
			ThemeHelper.ShowExportModal(self.root, "导出阵法配置 - " .. d.id, DataBridge.ExportRitualSnippet(d), pal)
		end
	end)

	return self
end

function RitualPanel.SelectCurrent(self: Panel): ()
	RefreshWallButton(self)
	RefreshList(self)
	RebuildInspector(self)
	local d = self.drafts[self.selectedIdx]
	if d then
		LoadTexture(self, d, false, false)
	end
end

function RitualPanel.Activate(self: Panel, autoFocus: boolean?): ()
	self.walls = DataBridge.GetRitualWalls()
	self.root.Visible = true
	RefreshModeButtons(self)
	self:SelectCurrent()
	if autoFocus then
		self.stage:FocusWallCamera(self.walls[self.selectedWallIdx])
	end
end

function RitualPanel.Deactivate(self: Panel): ()
	self.playingAnim = false
	if self.interactMode ~= "Free" then
		SetInteractMode(self, "Free")
	end
	self.root.Visible = false
end

function RitualPanel.Destroy(self: Panel): ()
	self.playingAnim = false
	if self.interactMode ~= "Free" then
		self.viewport.SetActive(false, nil, nil)
	end
	if self.thumbEditable then
		self.thumbEditable:Destroy()
		self.thumbEditable = nil
	end
end

return RitualPanel
