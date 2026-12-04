-- 离线回归：验证 RuneStudio 数据契约、纯 Luau 图腾/阵法烘焙、运行时合并覆盖与 .rbxmx 模型结构
local fs = require('@lune/fs')
local luau = require('@lune/luau')
local serde = require('@lune/serde')
local roblox = require('@lune/roblox')

local Base64 = require('./RuneStudio_Base64')
local TotemBaker = require('./RuneStudio_TotemBaker')
local RitualBaker = require('./RuneStudio_RitualBaker')
local BodySurfaceData = require('./BodySurfaceData')
local RuneStudioStore = require('./RuneStudioStore')
local TotemConfig = require('./RuneTotemConfig')
local MaskData = require('./RuneTotemMaskData')
local PatternData = require('./WallRitualPatternData')

local checks = 0
local function check(cond: boolean, msg: string)
	assert(cond, msg)
	checks += 1
end

-- 1. Base64 往返一致
for _, len in { 1, 2, 3, 7, 1152 } do
	local src = buffer.create(len)
	for i = 0, len - 1 do
		buffer.writeu8(src, i, (i * 37 + 13) % 256)
	end
	local b64 = Base64.Encode(src)
	local decoded = RuneStudioStore.DecodeBase64(b64, len)
	check(buffer.tostring(src) == buffer.tostring(decoded), 'Base64 roundtrip matches for length ' .. tostring(len))
end

-- 2. TotemBaker 正面投影与 UV 烘焙
local bounds = TotemBaker.ComputeBounds(BodySurfaceData.Parts)
check(bounds.maxX > bounds.minX and bounds.maxY > bounds.minY, 'TotemBaker computes valid projection bounds')
check(#bounds.frontTris > 100, 'TotemBaker collects front-facing triangles')

local rawW, rawH = 64, 64
local totemRaw = buffer.create(rawW * rawH * 4)
for y = 16, 48 do
	for x = 16, 48 do
		local off = (y * rawW + x) * 4
		buffer.writeu8(totemRaw, off, 198)
		buffer.writeu8(totemRaw, off + 1, 107)
		buffer.writeu8(totemRaw, off + 2, 255)
		buffer.writeu8(totemRaw, off + 3, 255)
	end
end
local bakedTotem = TotemBaker.Bake(totemRaw, rawW, rawH, 'FrontProjection', BodySurfaceData.Parts, bounds, 128)
check(bakedTotem.totalCells > 50, 'TotemBaker FrontProjection produces non-empty 96x96 mask')
check(#bakedTotem.partCells >= 1, 'TotemBaker FrontProjection assigns partCells')
check(buffer.len(bakedTotem.previewUvPixels) == 128 * 128 * 4, 'TotemBaker produces UV preview buffer')

-- 3. RitualBaker 透明 PNG 拓扑烘焙与源头探测
local sigilRaw = buffer.create(rawW * rawH * 4)
for y = 8, 55 do
	for x = 8, 55 do
		local dx = x - 31.5
		local dy = y - 31.5
		local r = math.sqrt(dx * dx + dy * dy)
		if math.abs(r - 20) <= 3 or math.abs(dx) <= 2 or math.abs(dy) <= 2 then
			local off = (y * rawW + x) * 4
			buffer.writeu8(sigilRaw, off, 240)
			buffer.writeu8(sigilRaw, off + 1, 32)
			buffer.writeu8(sigilRaw, off + 2, 48)
			buffer.writeu8(sigilRaw, off + 3, 240)
		end
	end
end
local detectedSeeds = RitualBaker.AutoDetectSeeds(sigilRaw, rawW, rawH, 4)
check(#detectedSeeds == 4, 'RitualBaker detects 4 peripheral seeds')
local bakedRitual = RitualBaker.Bake(sigilRaw, rawW, rawH, detectedSeeds, 64)
check(bakedRitual.totalCells >= 4 and #bakedRitual.cells == bakedRitual.totalCells, 'RitualBaker builds macro cells')
check(bakedRitual.microTotal > 50, 'RitualBaker builds 64x64 micro cells')
check(#bakedRitual.microSeedIds >= 1, 'RitualBaker records micro seed IDs')

-- 4. RuneStudioStore 动态覆盖与追加集成测试
local root = roblox.Instance.new('Folder')
root.Name = 'RuneStudioData'
local totemsFolder = roblox.Instance.new('Folder')
totemsFolder.Name = 'Totems'
totemsFolder.Parent = root

local customTotem = roblox.Instance.new('Folder')
customTotem.Name = 'StudioCustomTotem'
customTotem:SetAttribute('Id', 'StudioCustomTotem')
customTotem:SetAttribute('Enabled', true)
customTotem:SetAttribute('MaskTextureUri', 'rbxassetid://999888777')
customTotem:SetAttribute('SourceType', 'FrontProjection')
customTotem:SetAttribute('CompleteThreshold', 0.88)
customTotem:SetAttribute('PartMinCoverage', 0.75)
customTotem:SetAttribute('BrushColor', roblox.Color3.fromRGB(80, 220, 255))
customTotem:SetAttribute('GridSize', bakedTotem.gridSize)
customTotem:SetAttribute('MinX', bakedTotem.minX)
customTotem:SetAttribute('MaxX', bakedTotem.maxX)
customTotem:SetAttribute('MinY', bakedTotem.minY)
customTotem:SetAttribute('MaxY', bakedTotem.maxY)
customTotem:SetAttribute('ChestX', bakedTotem.chestX)
customTotem:SetAttribute('ChestY', bakedTotem.chestY)
customTotem:SetAttribute('MaxRadius', bakedTotem.maxRadius)
customTotem:SetAttribute('TotalCells', bakedTotem.totalCells)
customTotem.Parent = totemsFolder

local bitsVal = roblox.Instance.new('StringValue')
bitsVal.Name = 'MaskBitsB64'
bitsVal.Value = bakedTotem.bitsB64
bitsVal.Parent = customTotem

local partsVal = roblox.Instance.new('StringValue')
partsVal.Name = 'PartCellsJson'
partsVal.Value = serde.encode('json', bakedTotem.partCells)
partsVal.Parent = customTotem

local ritualsFolder = roblox.Instance.new('Folder')
ritualsFolder.Name = 'WallRituals'
ritualsFolder:SetAttribute('DefaultId', 'custom-eclipse')
ritualsFolder.Parent = root

local customRitual = roblox.Instance.new('Folder')
customRitual.Name = 'custom-eclipse'
customRitual:SetAttribute('Id', 'custom-eclipse')
customRitual:SetAttribute('Label', '月蚀法阵')
customRitual:SetAttribute('Enabled', true)
customRitual:SetAttribute('Weight', 50)
customRitual:SetAttribute('TextureUri', 'rbxassetid://111222333')
customRitual:SetAttribute('GlowColor', roblox.Color3.fromRGB(120, 40, 255))
customRitual:SetAttribute('CoreColor', roblox.Color3.fromRGB(230, 220, 255))
customRitual:SetAttribute('ScorchColor', roblox.Color3.fromRGB(8, 4, 16))
customRitual:SetAttribute('BrushRadiusUV', 0.055)
customRitual:SetAttribute('GridSize', bakedRitual.gridSize)
customRitual:SetAttribute('TotalCells', bakedRitual.totalCells)
customRitual:SetAttribute('MicroGridSize', bakedRitual.microGridSize)
customRitual:SetAttribute('MicroTotal', bakedRitual.microTotal)
customRitual.Parent = ritualsFolder

local function AddSV(p, n, v)
	local sv = roblox.Instance.new('StringValue')
	sv.Name = n
	sv.Value = v
	sv.Parent = p
end
AddSV(customRitual, 'SeedCellIdsJson', serde.encode('json', bakedRitual.seedCellIds))
AddSV(customRitual, 'MicroSeedIdsJson', serde.encode('json', bakedRitual.microSeedIds))
AddSV(customRitual, 'CellMapB64', bakedRitual.cellMapB64)
AddSV(customRitual, 'SpreadMapB64', bakedRitual.spreadMapB64)
AddSV(customRitual, 'CellsJson', serde.encode('json', bakedRitual.cells))
AddSV(customRitual, 'MicroMapB64', bakedRitual.microMapB64)
AddSV(customRitual, 'MicroCoordsB64', bakedRitual.microCoordsB64)

RuneStudioStore.SetTestSource(root, function(raw)
	return serde.decode('json', raw)
end)
TotemConfig.Reload()
MaskData.Reload()
PatternData.Reload()

local gotTotem = TotemConfig.Get('StudioCustomTotem')
check(gotTotem.id == 'StudioCustomTotem' and gotTotem.sourceType == 'FrontProjection', 'TotemConfig loads custom FrontProjection totem')
check(gotTotem.completeThreshold == 0.88, 'TotemConfig preserves custom threshold')
local gotMask = MaskData.Get('StudioCustomTotem')
check(gotMask.totalCells == bakedTotem.totalCells, 'MaskData loads custom baked 96x96 mask')

local gotRitual = PatternData.GetTemplate(nil)
check(gotRitual.id == 'custom-eclipse' and gotRitual.sigil ~= nil, 'WallRitualPatternData respects DefaultId override')
check(gotRitual.sigil and gotRitual.sigil.MicroTotal == bakedRitual.microTotal, 'WallRitualPatternData loads custom micro topology')
check(gotRitual.tuning and gotRitual.tuning.brushRadiusUV == 0.055, 'WallRitualPatternData loads custom brushRadiusUV')

-- 清理测试源并验证回退
RuneStudioStore.SetTestSource(nil, nil)
TotemConfig.Reload()
MaskData.Reload()
PatternData.Reload()
check(PatternData.GetTemplate(nil).id == 'wall-seal', 'WallRitualPatternData restores built-in default after clearing store')

-- 5. 验证目标插件目录下单文件 .plugin.lua 可正常编译且桥接契约完整
local targetPluginPath = 'C:\\Users\\herong\\Desktop\\work\\Plugins\\DemonShop\\RuneStudio.plugin.lua'
local targetConfigPath = 'C:\\Users\\herong\\Desktop\\work\\Plugins\\DemonShop\\ProjectConfig.plugin.lua'
local legacyWallPath = 'C:\\Users\\herong\\Desktop\\work\\Plugins\\DemonShop\\WallRitualStudio.plugin.lua'

check(fs.isFile(targetPluginPath), 'RuneStudio.plugin.lua exists in Plugins/DemonShop')
check(not fs.isFile(legacyWallPath), 'Legacy WallRitualStudio.plugin.lua was removed')

local pluginSource = fs.readFile(targetPluginPath)
check(string.find(pluginSource, 'rune-studio', 1, true) ~= nil, 'Plugin registers rune-studio tool id')
check(string.find(pluginSource, 'ProjectToolsBridge_v2', 1, true) ~= nil, 'Plugin uses ProjectToolsBridge_v2')
local compiled = luau.compile(pluginSource)
check(#compiled > 0, 'Bundled RuneStudio.plugin.lua compiles cleanly as valid Luau')

local cfgSource = fs.readFile(targetConfigPath)
check(string.find(cfgSource, 'rune%-studio') ~= nil and string.find(cfgSource, 'wall%-ritual') == nil,
	'ProjectConfig.plugin.lua replaced wall-ritual with rune-studio')

print(string.format('PASS: %d RuneStudio store, baker and plugin assertions', checks))
