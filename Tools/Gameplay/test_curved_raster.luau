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
view:SetTotem('body', Config.Paint.Rune.Totems.defaultId)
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
		local guide = texture.effects.guide
		local expected = R.Color3.new(1, 1, 1):Lerp(guide.color, alpha / 255 * guide.opacity)
		check(pr == math.round(expected.R * 255) and pg == math.round(expected.G * 255) and pb == math.round(expected.B * 255),
			'unactivated guide tint follows mask alpha, including antialiased edges')
	else
		pureWhitePixels += 1
		check(pr == 255 and pg == 255 and pb == 255, 'background outside totem remains white')
	end
end
check(guidePixels > 200 and pureWhitePixels > 1000,
	string.format('synthetic RGBA totem guide fill loaded cleanly (guide=%d, white=%d)', guidePixels, pureWhitePixels))

local assistPart
for partName, indices in texture.totem.partPixels do
	if #indices > 0 then
		assistPart = partName
		break
	end
end
local beforeHighlight = buffer.tostring(texture.pixels)
check(assistPart and view:SetAssistPart('body', assistPart, false) and texture.assistHighlight ~= nil,
	'an unfinished part can display a gap highlight')
local atStart = buffer.tostring(texture.pixels)
check(atStart ~= beforeHighlight, 'the part highlight changes the actual surface atlas')
check(view:GetAssistColor('body') == texture.assistHighlight.gapColor,
	'GetAssistColor matches the active part highlight accent color')
view:Update('body')
for _, index in texture.totem.partPixels[assistPart] do
	check(buffer.readu8(texture.totem.maskPixels, index * 4 + 3) > 0, 'highlight stays strictly within mask alpha > 0')
	check(buffer.readu8(texture.activated, index) == 0, 'unpainted gap pixels remain independent from paint coverage')
end
for i = 0, texture.size * texture.size - 1 do
	if buffer.readu8(texture.totem.maskPixels, i * 4 + 3) == 0 then
		check(buffer.readu8(texture.pixels, i * 4) == 255
			and buffer.readu8(texture.pixels, i * 4 + 1) == 255
			and buffer.readu8(texture.pixels, i * 4 + 2) == 255,
			'highlight never bleeds onto unmasked skin')
		break
	end
end
view:SetAssistPart('body', nil, false)
check(buffer.tostring(texture.pixels) == beforeHighlight, 'clearing restores the original atlas exactly')
view:Update('body')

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
local outsideNew = view:ApplyDot('body', 2.8, -2.5, Config.Paint.Brush.Radius, true)
view:Update('body')
check(outsideNew == 0 and #texture.image.writes == beforeOutsideWrites and buffer.tostring(texture.pixels) == beforePixels,
	'stroking outside totem pattern produces zero activation and zero pixel writes')

-- 2. 画在图腾正中（(0, 0) 眼眸中心）：立即激活 Core + Glow 并触发 0.25s 亮白瞬闪
B.step = 0.001
local writesBeforeDot = #texture.image.writes
local insideNew = view:ApplyDot('body', 0, 0, Config.Paint.Brush.Radius, true)
check(insideNew > 50, 'stroking totem core activates >50 core pixels immediately, got ' .. tostring(insideNew))
view:Update('body')
check(view:IsReady('body') and #texture.image.writes > writesBeforeDot, 'activated dot submits dirty chunks cleanly')

-- 验证瞬时温和提亮高于基准原色，等待 落笔高亮时长 后平滑回落到合成图腾原图色彩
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

local flashDuration = math.max(TotemConfig.Get(Config.Paint.Rune.Totems.defaultId).effects.strokeFlash.seconds, Config.Paint.Rune.StrokeGlow.MinSeconds)
B.time += flashDuration + 0.08
view:Update('body')
check(#texture.flashes == 0, 'activation flash clears cleanly after 落笔高亮时长')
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
local repeatNew = view:ApplyDot('body', 0, 0, Config.Paint.Brush.Radius, true)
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
waveView:SetTotem('wave', Config.Paint.Rune.Totems.defaultId)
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
	dotRadius = Config.Paint.Brush.Radius,
	totemId = Config.Paint.Rune.Totems.defaultId,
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
warm:SetTotem('w', Config.Paint.Rune.Totems.defaultId)
warm:Bind('w', B.Model(parts), {})
B.step = 0
warm:Warmup('w')
check(warm.textures.w ~= nil and warm.textures.w.size == 1024 and warm:IsReady('w'), 'Warmup initializes ready 1024px mask texture')
warm:Destroy()

local prewarmView = View.new()
prewarmView:Prewarm()
local defaultTotem = TotemConfig.Get(Config.Paint.Rune.Totems.defaultId)
local prewarmedLookup = prewarmView.totemAssets[defaultTotem.maskTextureUri]
check(prewarmedLookup ~= nil and prewarmedLookup[1024] ~= nil and prewarmedLookup[512] ~= nil,
	'Prewarm decodes and builds 1024 and 512 TotemLookup caches')
local guideKey1024 = defaultTotem.id .. '||' .. tostring(Config.Paint.Texture.ActiveSize)
local guideKey512 = defaultTotem.id .. '||' .. tostring(Config.Paint.Texture.ObserverSize)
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

-- 关闭指定图腾的底稿和落笔高亮仍保留有效区着色。
local muted = TotemConfig.Get('WatcherMark')
muted.effects.guide.enabled = false
muted.effects.strokeFlash.enabled = false
local mutedView = View.new()
mutedView:SetTotem('muted', muted.id)
mutedView:SetAlwaysVisible('muted', true)
mutedView:Bind('muted', B.Model(parts), {})
mutedView:Update('muted')
local mutedTexture = mutedView.textures.muted
local opaqueIndex = mutedTexture.totem.coreIndices[1]
check(buffer.readu8(mutedTexture.pixels, opaqueIndex * 4) == 255, 'disabled guide keeps the untouched white base')
check(mutedView:ApplyDot('muted', 0, 0, Config.Paint.Brush.Radius, true) > 0 and #mutedTexture.flashes == 0,
	'disabled stroke flash preserves pixel activation without scheduling a flash')
mutedView:Destroy()
muted.effects.guide.enabled = true
muted.effects.strokeFlash.enabled = true

-- 头部底稿使用头部 UV，落笔后更新实际绑定到头部的图集。
do
	local source = Data.Parts.Head
	local head = R.Instance.new('Part')
	head.Name, head.Size = 'Head', source.size
	head:SetAttribute('SurfaceVersion', Curve.Version)
	head:SetAttribute('Paintable', true)
	local headModel = B.Model({ head })
	local headView = View.new()
	B.headOnlyMask = true
	headView:SetTotem('head', 'VortexCurse')
	headView:SetAlwaysVisible('head', true)
	headView:Bind('head', headModel, {})
	headView:Update('head')
	local texture = headView.textures.head
	check(#texture.totem.coreIndices > 0 and headModel.meshes[1].TextureContent == texture.image,
		'head-only totem binds a visible guide to the head mesh')
	local before = buffer.tostring(texture.image.pixels)
	local sample = Curve.Intersect(head, R.Vector3.new(0, 0, 5), -R.Vector3.zAxis, 10)
	assert(sample, 'head fixture must be hit by a frontal brush ray')
	local rest = Curve.ToModelRest('Head', Curve.Point(head, sample))
	check(headView:SetAssistPart('head', 'Head', true), 'unfinished head rune has a visible highlight')
	check(texture.assistHighlight ~= nil and texture.assistHighlight.gapColor == R.Color3.fromRGB(255, 196, 24),
		'VortexCurse auto-selects high-contrast warm gold gap color')
	check(headView:ApplyDot('head', rest.X, rest.Y, Config.Paint.Brush.AssistTraceRadius, false) > 0,
		'painting the Head activates its totem pixels')
	headView:SetAssistPart('head', nil, false)
	local hitIndex
	for _, index in texture.totem.coreIndices do
		if buffer.readu8(texture.activated, index) == 255 and buffer.readu8(texture.totem.maskPixels, index * 4 + 3) >= 96 then
			hitIndex = hitIndex or index
		end
		buffer.writeu8(texture.activated, index, 255)
	end
	assert(hitIndex)
	check(not headView:SetAssistPart('head', 'Head', false), 'a fully painted part stops displaying fill highlight')
	-- 重现只剩一个纹理像素的缺口，仍应高亮部位并保持严格遮罩边界不外扩到皮肤。
	buffer.writeu8(texture.activated, hitIndex, 0)
	check(headView:SetAssistPart('head', 'Head', false), 'a single remaining pixel still highlights the part')
	for i = 0, texture.size * texture.size - 1 do
		if buffer.readu8(texture.totem.maskPixels, i * 4 + 3) == 0 then
			if buffer.readu8(texture.pixels, i * 4) ~= 255
				or buffer.readu8(texture.pixels, i * 4 + 1) ~= 255
				or buffer.readu8(texture.pixels, i * 4 + 2) ~= 255 then
				check(false, 'part highlight never bleeds outside mask alpha > 0')
			end
		end
	end
	headView:Update('head')
	check(buffer.tostring(texture.image.pixels) ~= before, 'activated head rune reaches the displayed EditableImage')
	headView:Destroy()
	B.headOnlyMask = false
	head:Destroy()
end

view:Destroy()
-- 模拟录屏中的长腿白膜：笔尖尚在膝盖时，小腿远端不能点亮。
do
	B.legOnlyMask = true
	local leg = R.Instance.new('Part')
	leg.Name = 'LeftLowerLeg'
	leg.Size = R.Vector3.new(.5833387, 1.3006644, .5715623)
	leg:SetAttribute('SurfaceVersion', Curve.Version)
	leg:SetAttribute('Paintable', true)
	local legView = View.new()
	legView:SetTotem('leg', 'AlchemyArray')
	legView:SetAlwaysVisible('leg', true)
	legView:Bind('leg', B.Model({ leg }), {})
	legView:Update('leg')
	local atlas = legView.textures.leg
	local center = R.Vector3.new(0, .22, 0)
	local rest = Curve.PaintRestPoint(leg, center)
	local radius = Config.Paint.Brush.Radius
	check(legView:ApplyDot('leg', rest.X, rest.Y, radius, false, leg.Name) > 0, 'visible shin receives ink')
	local source = Data.Parts[leg.Name]
	local near, far = 0, 0
	for _, i in atlas.totem.partPixels.LeftLowerLeg do
		local x = buffer.readf32(atlas.totem.rxBuf, i * 4)
		local y = buffer.readf32(atlas.totem.ryBuf, i * 4)
		local dx = (x - source.restOffset.X) * leg.Size.X / source.size.X - center.X
		local dy = (y - source.restOffset.Y) * leg.Size.Y / source.size.Y - center.Y
		local distance = math.sqrt(dx * dx + dy * dy)
		local painted = buffer.readu8(atlas.activated, i) > 0
		if distance < radius - .001 then
			check(painted, 'missing ink inside visible footprint')
			near += 1
		elseif distance > radius + .001 then
			check(not painted, 'ink extends beyond visible footprint')
			far += 1
		end
	end
	check(near > 0 and far > 0, 'both sides of the brush boundary were sampled')
	legView:Destroy()
	leg:Destroy()
	B.legOnlyMask = false
end
-- 验证大区联动与未完成前单部件隔离：涂小腿脚踝底端不跨缝染脚；CompleteRegionParts 同步补亮、炽光脉冲并解锁脚部流光。
do
	B.legAndFootMask = true
	local legParts = {}
	for _, name in { 'LeftUpperLeg', 'LeftLowerLeg', 'LeftFoot' } do
		local p = R.Instance.new('Part')
		p.Name = name
		p.Size = Data.Parts[name].size
		p:SetAttribute('SurfaceVersion', Curve.Version)
		p:SetAttribute('Paintable', true)
		table.insert(legParts, p)
	end
	local lowerLeg = legParts[2]
	local lfView = View.new()
	lfView:SetTotem('legFoot', 'AlchemyArray')
	lfView:SetAlwaysVisible('legFoot', true)
	lfView:Bind('legFoot', B.Model(legParts), {})
	lfView:Update('legFoot')
	local atlas = lfView.textures.legFoot
	local ankleLocal = R.Vector3.new(0, -lowerLeg.Size.Y * 0.42, 0)
	local ankleRest = Curve.PaintRestPoint(lowerLeg, ankleLocal)
	check(lfView:ApplyDot('legFoot', ankleRest.X, ankleRest.Y, Config.Paint.Brush.Radius, false, 'LeftLowerLeg') > 0,
		'painting lower leg near ankle activates lower leg pixels')
	local shinLit = 0
	for _, idx in atlas.totem.partPixels.LeftLowerLeg do
		if buffer.readu8(atlas.activated, idx) > 0 then shinLit += 1 end
	end
	check(shinLit > 0, 'lower leg pixels activated')
	local footPixels = atlas.totem.partPixels.LeftFoot
	check(footPixels ~= nil and #footPixels > 0, 'synthetic legAndFootMask includes LeftFoot pixels')
	for _, idx in footPixels do
		check(buffer.readu8(atlas.activated, idx) == 0, 'painting lower leg must not bleed into LeftFoot before region complete')
	end
	lfView:CompleteRegionParts('legFoot', { 'LeftUpperLeg', 'LeftLowerLeg', 'LeftFoot' })
	for _, idx in footPixels do
		if buffer.readu8(atlas.totem.maskPixels, idx * 4 + 3) > 0 then
			check(buffer.readu8(atlas.activated, idx) == 255, 'CompleteRegionParts activates all LeftFoot rune pixels')
		end
	end
	local footPartId: number? = nil
	for pid, pname in atlas.totem.partNames do
		if pname == 'LeftFoot' then
			footPartId = pid
			break
		end
	end
	check(footPartId ~= nil and atlas.unlockedFlowPartIds[footPartId] == true,
		'CompleteRegionParts unlocks flow glow for LeftFoot')
	check(#atlas.flashes > 0, 'CompleteRegionParts records region pulse flash')
	lfView:Destroy()
	for _, p in legParts do p:Destroy() end
	B.legAndFootMask = false
end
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
