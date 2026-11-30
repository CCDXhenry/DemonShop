-- 正式曲面图腾遮罩画层回归：淡暗紫底色填充引导、画外零响应、RGBA 彩色图腾还原与温和闪白衰减、64×64 脏块提交、波纹扫描、全点亮、镜像共享、LRU 与异常处理
local R = require('@lune/roblox')
local View = require('./CurvedPaintView')
local Curve = require('./CurvedSurface')
local Data = require('./BodySurfaceData')
local Config = require('./GameConfig')
local TotemConfig = require('./RuneTotemConfig')
local B = require('./CurvedRasterBoundary')
local Upload = require('./VisualUpload')
local Net = require('./VisualNet')
local count = 0
local function check(value, message)
	assert(value, message)
	count += 1
end

local parts = {}
for _, name in { 'UpperTorso', 'LowerTorso', 'LeftHand', 'LeftFoot' } do
	local part = R.Instance.new('Part')
	part.Name, part.Size = name, Data.Parts[name].size
	part:SetAttribute('Paintable', true)
	part:SetAttribute('SurfaceVersion', Curve.Version)
	table.insert(parts, part)
end
local model = B.Model(parts)
local records = {}
local view = View.new()
view.diagnostics = { submitted = 0, completed = 0, scanned = 0, commits = 0, commitSeconds = 0 }
view:SetTotem('body', Config.RuneTotemDefaultId)
view:SetAlwaysVisible('body', true)
view:Bind('body', model, records)
view:Update('body')
local texture = view.textures.body
check(texture ~= nil and view:IsReady('body') and #texture.image.writes == 1, 'empty active totem texture initialized with dark tint guide fill and ready')
check(texture.size == 1024 and model.meshes[1].TextureContent == texture.image, 'active texture attached at full 1024 resolution')

-- 验证未激活状态：图腾线条像素（alpha > 0）显示淡暗紫底色填充，图腾外区域保持纯白底色
local guidePixels, pureWhitePixels = 0, 0
for i = 0, texture.size * texture.size - 1 do
	local alpha = buffer.readu8(texture.totem.maskPixels, i * 4 + 3)
	local act = buffer.readu8(texture.activated, i)
	check(act == 0, 'initially all totem pixels start unactivated')
	local pr = buffer.readu8(texture.pixels, i * 4)
	local pg = buffer.readu8(texture.pixels, i * 4 + 1)
	local pb = buffer.readu8(texture.pixels, i * 4 + 2)
	if alpha > 0 then
		guidePixels += 1
		check(pr < 250 or pg < 250 or pb < 250, 'unactivated totem pixel shows tinted dark purple guide fill')
	else
		pureWhitePixels += 1
		check(pr == 255 and pg == 255 and pb == 255, 'background outside totem remains white')
	end
end
check(guidePixels > 200 and pureWhitePixels > 1000,
	string.format('synthetic RGBA totem guide fill loaded cleanly (guide=%d, white=%d)', guidePixels, pureWhitePixels))

-- 副白膜共用中心图集。流送重绑和离开批次会重新绑定或解除引用。
local follower = B.Model(parts)
view:SetMirror('follower', 'body')
view:Bind('follower', follower, {})
check(follower.meshes[1].TextureContent == texture.image and view.textures.follower == nil, 'follower renders the same live pixels without an extra atlas')
view:Remove('follower')
local rebound = B.Model(parts)
view:Bind('follower', rebound, {})
check(rebound.meshes[1].TextureContent == texture.image, 'streaming rebind restores the shared atlas')
view:ReleaseMirrors('body')
check(rebound.meshes[1].TextureContent == B.Content.none and not texture.image.destroyed, 'unlink clears only the follower texture')
view:Remove('follower')

-- 1. 画在图腾外（例如远离胸部的右下坐标）：必须返回 0 且不修改任何 activated / image 像素
local beforeOutsideWrites = #texture.image.writes
local beforePixels = buffer.tostring(texture.pixels)
local outsideNew = view:ApplyDot('body', 2.8, -2.5, Config.BrushRadius, true)
view:Update('body')
check(outsideNew == 0 and #texture.image.writes == beforeOutsideWrites and buffer.tostring(texture.pixels) == beforePixels,
	'stroking outside totem pattern produces zero activation and zero pixel writes')

-- 2. 画在图腾正中（(0, 0) 眼眸中心）：立即激活 Core + Glow 并触发 0.25s 亮白瞬闪
B.step = 0.001
local writesBeforeDot = #texture.image.writes
local insideNew = view:ApplyDot('body', 0, 0, Config.BrushRadius, true)
check(insideNew > 50, 'stroking totem core activates >50 core pixels immediately, got ' .. tostring(insideNew))
view:Update('body')
check(view:IsReady('body') and #texture.image.writes > writesBeforeDot, 'activated dot submits dirty chunks cleanly')

-- 验证瞬时温和提亮高于基准原色，等待 RuneAppearSeconds 后平滑回落到合成图腾原图色彩
local solidSample: number? = nil
local edgeSample: number? = nil
for _, idx in texture.totem.coreIndices do
	if buffer.readu8(texture.activated, idx) > 0 then
		local alpha = buffer.readu8(texture.totem.maskPixels, idx * 4 + 3)
		if alpha == 255 and not solidSample then
			solidSample = idx
		elseif alpha > 0 and alpha < 255 and not edgeSample then
			edgeSample = idx
		end
		if solidSample and edgeSample then
			break
		end
	end
end
check(solidSample ~= nil, 'activated dot populates solid RGBA totem pixels')
local sampleIdx = solidSample :: number
local maskR = buffer.readu8(texture.totem.maskPixels, sampleIdx * 4)
local maskG = buffer.readu8(texture.totem.maskPixels, sampleIdx * 4 + 1)
local maskB = buffer.readu8(texture.totem.maskPixels, sampleIdx * 4 + 2)
local flashR = buffer.readu8(texture.pixels, sampleIdx * 4)
local flashG = buffer.readu8(texture.pixels, sampleIdx * 4 + 1)
check(#texture.flashes > 0 and flashR > maskR and flashG > maskG, 'newly activated pixels get a gentle bright highlight initially')

B.time += Config.RuneAppearSeconds + 0.08
view:Update('body')
check(#texture.flashes == 0, 'activation flash clears cleanly after RuneAppearSeconds')
local settledR = buffer.readu8(texture.pixels, sampleIdx * 4)
local settledG = buffer.readu8(texture.pixels, sampleIdx * 4 + 1)
local settledB = buffer.readu8(texture.pixels, sampleIdx * 4 + 2)
check(settledR == maskR and settledG == maskG and settledB == maskB, 'activated pixel settles to exact RGBA mask color')
if edgeSample then
	local eIdx = edgeSample :: number
	local eA = buffer.readu8(texture.totem.maskPixels, eIdx * 4 + 3) / 255
	local eMaskG = buffer.readu8(texture.totem.maskPixels, eIdx * 4 + 1)
	local expectedG = math.floor(255 + (eMaskG - 255) * eA + 0.5)
	check(math.abs(buffer.readu8(texture.pixels, eIdx * 4 + 1) - expectedG) <= 1, 'semi-transparent edge pixel blends cleanly with white body')
end

-- 验证再次在同一坐标重复覆盖返回 0（防止重复粒子和特效）
local repeatNew = view:ApplyDot('body', 0, 0, Config.BrushRadius, true)
check(repeatNew == 0, 'repainting already activated totem pixels returns 0 new core pixels')

-- 3. 验证 64x64 脏矩形提交分块不合并整图
local partial, maxWriteDim = false, 0
for index = writesBeforeDot + 1, #texture.image.writes do
	local w = texture.image.writes[index]
	if w.size.X < texture.size or w.size.Y < texture.size then
		partial = true
	end
	maxWriteDim = math.max(maxWriteDim, w.size.X, w.size.Y)
end
check(partial and maxWriteDim <= 64, 'live dot commits use bounded <=64x64 dirty chunks')

-- 4. 验证献祭高亮 & 还原
view:SetSacrifice('body', 1)
local sacR = buffer.readu8(texture.image.pixels, sampleIdx * 4)
local sacG = buffer.readu8(texture.image.pixels, sampleIdx * 4 + 1)
check(sacR > settledR and sacG > settledG, 'sacrifice highlight brightens activated pixels cleanly')
view:SetSacrifice('body', 0)
check(buffer.tostring(texture.image.pixels) == buffer.tostring(texture.pixels), 'clearing sacrifice restores composite buffer')

-- 5. 验证 Wave 渐进波纹与 ActivateAll
local waveView = View.new()
local waveModel = B.Model(parts)
waveView:SetTotem('wave', Config.RuneTotemDefaultId)
waveView:SetAlwaysVisible('wave', true)
waveView:Bind('wave', waveModel, {})
waveView:Update('wave')
local waveTex = waveView.textures.wave
waveView:SetWaveProgress('wave', 0.12)
local act12 = 0
for _, idx in waveTex.totem.totemIndices do
	if buffer.readu8(waveTex.activated, idx) > 0 then
		act12 += 1
	end
end
waveView:SetWaveProgress('wave', 0.35)
local act35 = 0
for _, idx in waveTex.totem.totemIndices do
	if buffer.readu8(waveTex.activated, idx) > 0 then
		act35 += 1
	end
end
check(act12 > 0 and act35 > act12, string.format('SetWaveProgress sweeps monotonically outward (%d -> %d pixels)', act12, act35))
waveView:ActivateAll('wave', true)
local allAct = true
for _, idx in waveTex.totem.coreIndices do
	if buffer.readu8(waveTex.activated, idx) == 0 then
		allAct = false
		break
	end
end
check(allAct, 'ActivateAll completes 100% of totem core and glow pixels')
waveView:Destroy()

-- 6. 验证缓存驱逐后重连、旁观者降维重放（512px）、及 Dot 队列重放
view:Apply('body', {
	key = 's:1:1',
	version = 1,
	gesture = 1,
	part = 'UpperTorso',
	face = 1,
	u = 0.5,
	v = 0.5,
	glyph = 1,
	angle = 0,
	scale = 1,
	surfaceVersion = Curve.Version,
	mode = 'Dot',
	dotX = 0,
	dotY = 0.5,
	dotRadius = Config.BrushRadius,
	totemId = Config.RuneTotemDefaultId,
})
view:Update('body')
local oldImage = texture.image
view:RemoveTexture('body')
check(oldImage.destroyed, 'eviction destroys editable image')
view:Update(nil)
local rebuilt = view.textures.body
check(rebuilt ~= nil and rebuilt.size == 512, 'observer rebuild creates 512px atlas')
repeat view:Update(nil) until view:IsReady('body')
check(model.meshes[1].TextureContent == rebuilt.image, 'rebuilt observer atlas attaches cleanly')
view:Update('body')
repeat view:Update('body') until view:IsReady('body')
check(view.textures.body.size == 1024, 'upgrades back to 1024px when active body returns')

-- 7. 验证 Warmup、Prewarm 预加载预渲染及未完成本地光栅拦截 EndPaint
local warm = View.new()
warm:SetTotem('w', Config.RuneTotemDefaultId)
warm:Bind('w', B.Model(parts), {})
B.step = 0
warm:Warmup('w')
check(warm.textures.w ~= nil and warm.textures.w.size == 1024 and warm:IsReady('w'), 'Warmup initializes ready 1024px mask texture')
warm:Destroy()

local prewarmView = View.new()
prewarmView:Prewarm()
local defaultTotem = TotemConfig.Get(Config.RuneTotemDefaultId)
local prewarmedLookup = prewarmView.totemAssets[defaultTotem.maskTextureUri]
check(prewarmedLookup ~= nil and prewarmedLookup[1024] ~= nil and prewarmedLookup[512] ~= nil,
	'Prewarm decodes and builds 1024 and 512 TotemLookup caches')
local guideKey1024 = defaultTotem.id .. '||' .. tostring(Config.PaintActiveTextureSize)
local guideKey512 = defaultTotem.id .. '||' .. tostring(Config.PaintObserverTextureSize)
check(prewarmView.guideAtlases[guideKey1024] ~= nil and prewarmView.guideAtlases[guideKey512] ~= nil,
	'Prewarm prerenders 1024 and 512 initial dark-tint guide buffers')
check(prewarmView.gpuWarmed == true, 'Prewarm warms GPU EditableImage upload pipeline')
prewarmView:SetTotem('body', defaultTotem.id)
prewarmView:SetAlwaysVisible('body', true)
prewarmView:Bind('body', B.Model(parts), {})
prewarmView:Update('body')
local prewarmedTex = prewarmView.textures.body
check(prewarmedTex ~= nil and prewarmView:IsReady('body'), 'Prewarm makes first body bind ready immediately')
check(buffer.tostring(prewarmedTex.pixels) == buffer.tostring(prewarmView.guideAtlases[guideKey1024]),
	'first body bind reuses prerendered initial guide buffer directly')
prewarmView:Destroy()

table.clear(Net.requests)
local upload = Upload.new()
upload:Begin('session')
upload.closing = true
upload:Update({}, 1, 1, true, nil, false)
check(#Net.requests == 0, 'exit waits for local raster/ritual readiness')
upload:Update({}, 1.1, 1, true, nil, true)
check(#Net.requests == 1 and Net.requests[1].action == 'EndPaint', 'readiness releases final EndPaint')

view:Destroy()
local failed = View.new()
failed:Bind('body', model, records)
B.failNext = true
failed:Update('body')
check(failed.failed and failed.textures.body == nil and failed:IsReady('body'), 'image API failure releases raster wait')
failed:Destroy()
for _, part in parts do
	part:Destroy()
end
print('PASS: ' .. count .. ' production curved totem shader assertions')
