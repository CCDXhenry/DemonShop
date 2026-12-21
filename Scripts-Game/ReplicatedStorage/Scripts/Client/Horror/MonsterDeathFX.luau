-- 怪物 B 契约反噬与 C 逆向孵化。仅持有已击杀怪物及局部演出，随回合销毁。
--!strict
local ModelTemplates = require(game:GetService("ReplicatedStorage").Scripts.Shared.ModelTemplates)
local Death = {}
export type Playback = { update: (number) -> boolean, destroy: () -> () }
type Rig = { m: Model, vis: { BasePart }, b: { [string]: Bone } }
type Stage = { template: Model, fx: Model, scale: number, origin: CFrame, disposed: boolean, mesh: EditableMesh? }
type Vertex = { n: Vector3, id: number, u: number, v: number }
type Chunk = {
	n: Vector3,
	edges: { { Vector3 } },
	vs: { Vertex },
	delay: number,
	speed: number,
	lift: number,
	axis: Vector3,
	spin: number,
	life: number,
	point: Vector3?,
}
type Seam = { v: Vector3, path: { Vector3 }, h: number, lines: { Part }, time: number }
local V, C, A = Vector3.new, CFrame.new, CFrame.Angles
local sin, cos, pi = math.sin, math.cos, math.pi
local function sat(x: number)
	return math.clamp(x, 0, 1)
end
local function ease(t: number, a: number, b: number)
	local x = sat((t - a) / (b - a))
	return x * x * (3 - 2 * x)
end
local function hit(t: number, a: number, w: number)
	return math.exp(-((t - a) / w) ^ 2)
end
local function pool<T>(n: number, fn: (number) -> T): { T }
	local a: { T } = {}
	for i = 1, n do
		a[i] = fn(i)
	end
	return a
end
local function xy(a: number)
	return V(cos(a), sin(a), 0)
end
local function xz(a: number)
	return V(cos(a), 0, sin(a))
end
local function visible(r: Rig, a: number)
	local target = 1 - sat(a)
	for _, p in r.vis do
		if p.Transparency ~= target then
			p.Transparency = target
		end
	end
end

-- 缓存固定种子的球面 Voronoi 拓扑，避免每次击杀重算 O(N^4) 凸包
type CachedChunk = {
	n: Vector3,
	edges: { { Vector3 } },
	delay: number,
	speed: number,
	lift: number,
	axis: Vector3,
	spin: number,
	life: number,
}
type CachedSeam = { v: Vector3, path: { Vector3 }, h: number }
local VORONOI_COUNT = 22
local cachedVoronoi: { chunks: { CachedChunk }, seams: { CachedSeam } }? = nil
local function getVoronoiTopology(): { chunks: { CachedChunk }, seams: { CachedSeam } }
	local cached = cachedVoronoi
	if cached then
		return cached
	end
	local rand = Random.new(581)
	local function rnd(a: number, b: number)
		return rand:NextNumber(a, b)
	end
	local chunks: { CachedChunk } = pool(VORONOI_COUNT, function(i): CachedChunk
		local y = 1 - 2 * (i - 0.5) / VORONOI_COUNT
		local n = xz(i * 2.39996 + rnd(-0.1, 0.1)) * math.sqrt(1 - y * y) + V(0, y, 0)
		return {
			n = n,
			edges = {},
			delay = rnd(0, 0.078),
			speed = rnd(4, 11),
			lift = rnd(4, 12),
			axis = V(rnd(-1, 1), rnd(-1, 1), rnd(-1, 1)).Unit,
			spin = rnd(3, 10),
			life = rnd(0.62, 1.13),
		}
	end)
	local seamMap: { [number]: CachedSeam } = {}
	for i = 1, VORONOI_COUNT - 2 do
		for j = i + 1, VORONOI_COUNT - 1 do
			for k = j + 1, VORONOI_COUNT do
				local a, b, c = chunks[i], chunks[j], chunks[k]
				local v = (a.n - b.n):Cross(a.n - c.n).Unit
				if v:Dot(a.n) < 0 then
					v = -v
				end
				local ok = true
				local limit = v:Dot(a.n) + 0.00001
				for _, other in chunks do
					if v:Dot(other.n) > limit then
						ok = false
						break
					end
				end
				if ok then
					for _, pair in { { i, j }, { i, k }, { j, k } } do
						local key = pair[1] * 100 + pair[2]
						local e = seamMap[key]
						if e then
							local m = (v + e.v).Unit
							local side = (chunks[pair[1]].n - chunks[pair[2]].n).Unit
							local path = {
								e.v,
								(e.v:Lerp(v, 0.33) + side * 0.028).Unit,
								(e.v:Lerp(v, 0.64) - side * 0.026).Unit,
								v,
							}
							for _, index in pair do
								local edges = chunks[index].edges
								for h = 1, 3 do
									table.insert(edges, { path[h], path[h + 1] })
								end
							end
							e.path = path
							e.h = m.Y
						else
							seamMap[key] = { v = v, path = {}, h = -1 }
						end
					end
				end
			end
		end
	end
	local seams: { CachedSeam } = {}
	for _, e in seamMap do
		if #e.path > 0 and e.h > -0.84 then
			table.insert(seams, e)
		end
	end
	cachedVoronoi = { chunks = chunks, seams = seams }
	return cachedVoronoi :: { chunks: { CachedChunk }, seams: { CachedSeam } }
end
local rgb = Color3.fromRGB
local white = rgb(255, 236, 222)
local red = rgb(255, 19, 49)
local rose = rgb(255, 52, 109)
local purple = rgb(159, 46, 255)
local ink = rgb(24, 7, 35)
local ivory = rgb(234, 224, 205)
local ash = rgb(103, 95, 91)
-- 局部坐标和宽度均按制作骨架比例换算，骨骼端点则从实际动画反算。
local function bind(stage: Stage, rig: Rig, isB: boolean): (number) -> ()
	local rng = Random.new(317)
	local unit = stage.scale
	local function world(cf: CFrame): CFrame
		return stage.origin * (cf.Rotation + cf.Position * unit)
	end
	local function obj(f: Model, n: string, c: Color3, shape: Enum.PartType?, mat: Enum.Material?): Part
		local p = (stage.template:FindFirstChild(n) :: Part):Clone()
		p.Color = c
		if shape then
			p.Shape = shape
		end
		if mat then
			p.Material = mat
		end
		p.Parent = f
		return p
	end
	local function put(p: Part, cf: CFrame, sz: Vector3, opacity: number)
		if opacity <= 0.001 then
			if p.Transparency < 1 then
				p.Transparency = 1
			end
			return
		end
		p.Transparency = 1 - sat(opacity)
		p.Size = sz * unit
		p.CFrame = world(cf)
	end
	local function orb(f: Model, n: string, c: Color3, mat: Enum.Material?)
		return obj(f, n, c, Enum.PartType.Ball, mat)
	end
	local function ball(p: Part, v: Vector3, r: number, a: number)
		put(p, C(v), V(r, r, r), a)
	end
	local function line(p: Part, a: Vector3, b: Vector3, w: number, alpha: number)
		local d = (a - b).Magnitude
		if d < 0.002 or alpha <= 0 then
			if p.Transparency < 1 then
				p.Transparency = 1
			end
			return
		end
		put(p, CFrame.lookAt((a + b) * 0.5, b), V(w, w, d + 0.007), alpha)
	end
	local function disk(f: Model, n: string, c: Color3?, flat: boolean?)
		local p = obj(f, n, ink)
		local images: { ImageLabel } = {}
		for _, im in p:GetDescendants() do
			if im:IsA("ImageLabel") then
				im.ImageColor3 = c or Color3.new(1, 1, 1)
				table.insert(images, im)
			end
		end
		local lastAlpha = -1
		return function(cf: CFrame, w: number, s: number)
			local clamped = sat(s)
			if clamped <= 0.001 then
				if lastAlpha ~= 0 then
					lastAlpha = 0
					for _, im in images do
						im.ImageTransparency = 1
					end
				end
				return
			end
			lastAlpha = clamped
			for _, im in images do
				im.ImageTransparency = 1 - clamped
			end
			p.Size = (flat and V(w, 0.012, w) or V(w, w, 0.012)) * unit
			p.CFrame = world(cf)
		end
	end
	local function lamp(f: Model, col: Color3, range: number)
		local p = obj(f, "Emitter", ink)
		local l = p:FindFirstChildOfClass("PointLight") :: PointLight
		l.Color = col
		l.Range = range * unit
		return l, p
	end
	local function ring(f: Model, n: string, c: Color3, k: number)
		local list = pool(k, function()
			return obj(f, n, c)
		end)
		return function(cf: CFrame, r: number, w: number, a: number, phase: number?)
			for i, p in list do
				local z = (i - 1) * 2 * pi / k + (phase or 0)
				line(p, cf * (xy(z) * r), cf * (xy(z + 2 * pi / k) * r), w, a * (i % 7 == 0 and 0.59 or 1))
			end
		end
	end
	if isB then
		local rite = stage.fx
		local function bone(n: string): CFrame
			local cf = stage.origin:ToObjectSpace(rig.b[n].TransformedWorldCFrame)
			return cf.Rotation + cf.Position / unit
		end

		local seal = disk(rite, "OuterSigils")
		local compass = disk(rite, "Contract")
		local veil = disk(rite, "Rift", rgb(76, 4, 40))
		local orbit = disk(rite, "Orbit", rgb(64, 60, 255))
		local arc = ring(rite, "OrbitFilament", purple, 48)
		local blast = ring(rite, "Shock", red, 56)
		local core = orb(rite, "Singularity", ink)
		local flare = disk(rite, "Corona", rgb(230, 116, 255))
		local light, source = lamp(rite, red, 13)
		local locks = pool(4, function(i)
			return {
				seal = disk(rite, "Anchor"),
				cuff = ring(rite, "Cuff", red, 14),
				wire = obj(rite, "Tether", red),
				hot = obj(rite, "Filament", white),
				pulse = orb(rite, "Surge", white),
				runes = pool(5, function()
					return disk(rite, "Link")
				end),
			}
		end)
		local crown = pool(2, function()
			return ring(rite, "Crown", purple, 18)
		end)
		local glyphs = pool(14, function(i)
			return { draw = disk(rite, "Splinter"), angle = i * 2.4, size = rng:NextNumber(0.4, 1.3) }
		end)
		local cracks = pool(20, function(i)
			return obj(rite, "Fissure", i % 4 == 0 and purple or red)
		end)
		local function debris(f: Model)
			local parts = pool(45, function(i)
				local c = i % 3 == 0 and purple or red
				local p = i <= 14 and obj(f, "Shard", c, Enum.PartType.Wedge) or orb(f, "Mote", c)
				return {
					part = p,
					a = rng:NextNumber(0, 2 * pi),
					k = rng:NextNumber(0.5, 1),
					y = rng:NextNumber(-1, 1),
					h = rng:NextNumber(0.4, 1),
				}
			end)
			return function(t: number, o: Vector3)
				for i, d in parts do
					local p, a, k, y, h = d.part, d.a, d.k, d.y, d.h
					local u = sat(t / (0.46 + 0.65 * h))
					local shard = i <= 14
					local pos = o
						+ xy(a) * ((shard and 4.7 or 1) * k + (1 - (1 - u) ^ 3) * k * 6)
						+ V(0, -3 * u * u, y * u * 4)
					local w = (shard and 0.42 or 0.127) * k * (1 - u * u)
					put(
						p,
						C(pos) * A(u * 11, a + u * 9, a + u * 5),
						V(w, w * 0.47, w * (shard and 1.48 or 1)),
						(t >= 0 and 1 or 0) * (1 - ease(u, 0.5, 1))
					)
				end
			end
		end
		local scatter = debris(rite)

		local fragments = pool(14, function(i)
			return disk(rite, "ArcShard")
		end)
		local haze = pool(5, function(i)
			return disk(rite, "Wake")
		end)
		local marks = pool(14, function(i)
			return obj(rite, "Brand", i % 5 == 0 and purple or red)
		end)

		local function riteAt(t: number)
			local u = math.min(t, 1.48)
			local fold = ease(t, 1.58, 1.76)
			local on = ease(t, 0.065, 0.47) * (1 - fold)
			local dim = 1 - 0.53 * ease(t, 1.45, 1.51)
			local v = V(-0.2, 7.88, 2.35)
			local o = V(-0.2, 8.31, -0.43)
			local w = (0.32 + 0.68 * ease(t, 0.06, 0.5)) * (1 - 0.92 * fold)
			local flash = hit(t, 1.774, 0.062)
			visible(rig, 1 - ease(t, 1.673, 1.762))
			seal(C(v) * A(0, 0, u * 0.43 + fold), 15.6 * w, on * dim)
			compass(C(v - V(0, 0, 0.07)) * A(0, 0, -u * 0.59 - 0.4 * fold), 11.3 * w, on * dim * 0.4)
			veil(C(v + V(0, 0, 0.14)), 24 * w, on * 0.8)
			local cf = C(v - V(0, 0, 2.1)) * A(1.21, 0.25, 0.31 + u * 1.7)
			orbit(cf, 9.5 * w, on * 0.35)
			arc(cf, 4.44 * w, 0.026, on * 0.77, u * 2)
			local s = ease(t, 0.28, 0.63) * (1 - fold)
			for i, d in locks do
				local sign = i % 2 == 0 and 1 or -1
				local top = i < 3
				local k = sign < 0 and "r" or "l"
				local endPos = top
						and bone("hand_" .. k).Position:Lerp(bone(sign < 0 and "Bone.027" or "Bone.013").Position, 0.68)
					or bone("lowerleg." .. k) * V(0, 3.3, 0)
				local pos = v + V(sign * (top and 4.85 or 4.66), top and 5.89 or -5.35, -0.24)
				local alpha = ease(t, 0.17 + 0.043 * i, 0.48 + 0.042 * i) * (1 - ease(t, 1.58, 1.69))
				local wave = (sin(u * 23 + i * 2) + 1) / 2
				d.seal(C(pos) * A(0, 0, u * 1.8 * sign), 1.63, alpha)
				d.cuff(C(endPos) * A(0.53, 0.8 * sign, u * 4), 0.35 + 0.042 * wave, 0.049, alpha)
				line(d.wire, pos, endPos, 0.09, alpha * 0.74)
				line(d.hot, pos, endPos, 0.034, alpha)
				ball(d.pulse, pos:Lerp(endPos, (u * 2.5 + i * 0.27) % 1), 0.18, alpha)
				for j, r in d.runes do
					r(C(pos:Lerp(endPos, j / 6)) * A(0, 0.6 * sin(u * 7 + j), u * 3 + j), 0.28 + 0.055 * wave, alpha)
				end
			end
			for i, r in crown do
				r(
					C(bone("headring1").Position) * A(i * 0.83, 0.27, u * u * 6 * (i == 1 and 1 or -1)),
					0.94 + i * 0.075,
					0.03,
					s * 0.78,
					u
				)
			end
			local charge = ease(t, 1.05, 1.56) * (1 - ease(t, 1.76, 1.86))
			ball(core, o, 0.28 + charge * 1.06 + flash * 1.23, charge)
			core.Color = ink:Lerp(white, flash)
			flare(C(o - V(0, 0, 0.73)), 4.2 + flash * 10, charge * 0.88 + flash)
			light.Color = red:Lerp(purple, charge):Lerp(white, flash)
			source.CFrame = world(C(o))
			light.Brightness = on * 2 + charge * 3 + flash * 11
			blast(
				C(o) * A(0.43, 0, 0.2),
				0.35 + 8 * (1 - (1 - sat((t - 1.76) / 0.47)) ^ 3),
				0.064,
				ease(t, 1.75, 1.8) * (1 - ease(t, 1.81, 2.23))
			)
			for i, d in glyphs do
				local p, a, k = d.draw, d.angle, d.size
				local r = (u * 2.1 + i * 0.37) % 1
				local z = sat((t - 1.76) / 0.94)
				local pos = o
					+ xy(a + u * 0.47) * (k * 3.2 * (1 - fold) + z ^ 0.45 * 7)
					+ V(0, r * 0.46 - z * z * 3, -0.85)
				p(
					C(pos) * A(z * 7, k + z, a + u * 3),
					k * (0.45 + z * 0.55),
					ease(t, 1.15, 1.51) * (1 - ease(z, 0.21, 1))
				)
			end
			for i, p in cracks do
				local a = math.floor((i - 1) / 5) * 2.4
				local k = (i - 1) % 5
				local function pt(j: number)
					return v + xy(a + 0.068 * sin(j * 23 + a)) * ((j + 1) * 1.16 * w) - V(0, 0, 0.15)
				end
				line(p, pt(k), pt(k + 1), 0.04, ease(t, 1.25 + 0.06 * k, 1.52 + 0.038 * k) * (1 - fold))
			end
			local z = sat((t - 1.76) / 0.96)
			for i, r in fragments do
				local a = i * 2 * pi / 14 + 0.36
				local v2 = o + xy(a) * (1.9 + (1 - (1 - z) ^ 4) * (4.6 + i % 3)) + V(0, -3.4 * z * z, sin(i) * z * 3)
				r(
					C(v2) * A(z * 5 * sin(i), z * 6 * cos(i), a - pi * 0.5 + z * 4 * sin(i)),
					4.8 - z * 2,
					ease(t, 1.75, 1.81) * (1 - ease(z, 0.24, 0.98))
				)
			end
			for i, r in haze do
				local a = i * 2.4
				r(
					C(o + xy(a) * z * 4 + V(0, z * 1.8, 1.1)) * A(0, a * 0.25, z * 3),
					4 + z * 3,
					ease(t, 1.69, 1.81) * (1 - ease(z, 0.15, 1)) * 0.72
				)
			end
			for i, p in marks do
				local half = math.floor(#marks / 2)
				local k = i <= half and "l" or "r"
				local n = (i - 1) % half
				local names = { "lowerarm_" .. k, "forearm_" .. k, "hand_" .. k, k == "l" and "Bone.013" or "Bone.027" }
				local j = math.min(3, math.floor(n / 3) + 1)
				local a = bone(names[j]).Position
				local b = bone(names[j + 1]).Position
				local f = (n % 3) * 0.33
				line(
					p,
					a:Lerp(b, f) + V(0.035 * sin(i), 0, -0.09),
					a:Lerp(b, f + 0.18) + V(0.045 * cos(i), 0, -0.09),
					0.028,
					ease(t, 1.19 + j * 0.065, 1.49) * (1 - fold) * 0.83
				)
			end
			scatter(t - 1.76, o)
		end

		return riteAt
	end
	local nest = stage.fx
	local D = rig

	-- 球面 Voronoi 分区（复用模块级缓存拓扑）。相邻壳片共用裂边采样，断开后各自绕质心旋转。
	local rand = Random.new(581)
	local function rnd(a: number, b: number)
		return rand:NextNumber(a, b)
	end
	local topo = getVoronoiTopology()
	local count = #topo.chunks
	local chunks: { Chunk } = pool(count, function(i): Chunk
		local src = topo.chunks[i]
		return {
			n = src.n,
			edges = src.edges,
			vs = {},
			delay = src.delay,
			speed = src.speed,
			lift = src.lift,
			axis = src.axis,
			spin = src.spin,
			life = src.life,
		}
	end)
	local seams: { Seam } = {}
	for _, src in topo.seams do
		table.insert(seams, { v = src.v, path = src.path, h = src.h, lines = {}, time = 0 })
	end
	local radius = V(3.46, 3.62, 4.22)
	local membranePart: MeshPart? = nil
	-- 动态网格创建可能等待或被设备预算拒绝，绝不阻塞击杀消息与下一轮清理。
	local function prepare()
		if stage.disposed then
			return
		end
		local mesh = game:GetService("AssetService"):CreateEditableMesh()
		if not mesh then
			return
		end
		stage.mesh = mesh
		local function makeFace(a: Vertex, b: Vertex, c: Vertex)
			local face = mesh:AddTriangle(a.id, b.id, c.id)
			local hi = math.max(a.u, b.u, c.u)
			local ids: { number } = {}
			for _, p in { a, b, c } do
				local u = p.u
				if hi - u > 0.5 then
					u += 1
				end
				table.insert(ids, mesh:AddUV(Vector2.new(u, p.v)))
			end
			mesh:SetFaceUVs(face, ids)
		end
		for _, ch in chunks do
			local vertices: { [Vector3]: Vertex } = {}
			local function vertex(n: Vector3): Vertex
				if vertices[n] then
					return vertices[n]
				end
				local p = {
					n = n,
					id = mesh:AddVertex(n * radius),
					u = 0.5 + math.atan2(n.Z, n.X) / (2 * pi),
					v = math.acos(math.clamp(n.Y, -1, 1)) / pi,
				}
				vertices[n] = p
				table.insert(ch.vs, p)
				return p
			end
			local center = vertex(ch.n)
			for _, pair in ch.edges do
				local a, b = unpack(pair)
				if (a - ch.n):Cross(b - ch.n):Dot(ch.n) < 0 then
					a, b = b, a
				end
				local x, y = vertex(a), vertex(b)
				local m, n = vertex((a + ch.n).Unit), vertex((b + ch.n).Unit)
				makeFace(center, m, n)
				makeFace(m, x, y)
				makeFace(m, y, n)
			end
		end
		local membrane = game:GetService("AssetService"):CreateMeshPartAsync(Content.fromObject(mesh))
		if stage.disposed then
			membrane:Destroy()
			return
		end
		membrane.Size *= unit
		membrane.Name = "Amnion_Fracture"
		membrane.Anchored = true
		membrane.Massless = true
		membrane.CastShadow = false
		membrane.CanCollide = false
		membrane.CanQuery = false
		membrane.CanTouch = false
		membrane.Material = Enum.Material.SmoothPlastic
		membrane.TextureID = stage.template:GetAttribute("MembraneTexture") :: string
		membrane.Reflectance = 0.065
		membrane.Transparency = 1
		membrane.Parent = nest
		membranePart = membrane
	end
	task.defer(function()
		local ok = pcall(prepare)
		if not ok and stage.mesh then
			stage.mesh:Destroy()
			stage.mesh = nil
		end
	end)
	local flakes = pool(count, function()
		return obj(nest, "Flake", ivory, nil, Enum.Material.SmoothPlastic)
	end)
	local fractures: { Seam } = {}
	for _, e in seams do
		if e.path and e.h > -0.84 then
			e.lines = pool(3, function()
				return obj(nest, "Split", white)
			end)
			e.time = 2.325
				+ math.acos(math.clamp(e.path[2]:Dot(V(-0.49, 0.46, -0.74).Unit), -1, 1)) * 0.088
				+ rnd(0, 0.057)
			table.insert(fractures, e)
		end
	end
	local front = V(-0.57, 0.48, -0.72).Unit
	local back = V(0.83, 0.34, -0.49).Unit
	local function shape(n: Vector3, first: number, second: number)
		local f = math.max(0, n:Dot(front)) ^ 21
		local g = math.max(0, n:Dot(back)) ^ 18
		local b = 1 - 0.123 * n.Y + 0.018 * sin(n.X * 8 + n.Y * 6) * cos(n.Z * 8) + second * 0.22 * f + first * 0.14 * g
		return V(n.X * b, n.Y + 0.034 * second * f, n.Z * b)
	end
	local function shellAt(
		t: number,
		cf: CFrame,
		r: Vector3,
		close: number,
		drained: number,
		first: number,
		second: number
	)
		local elapsed = t - 2.748
		local membrane = membranePart
		local mesh = stage.mesh
		if membrane then
			membrane.CFrame = world(cf)
			if t > 2.778 and not membrane.DoubleSided then
				pcall(function()
					membrane.DoubleSided = true
				end)
			end
			membrane.Color = rgb(186, 165, 153):Lerp(rgb(135, 117, 111), drained * (1 - ease(t, 2.73, 2.84)))
			membrane.Transparency = 1
				- close * (0.437 + 0.155 * drained + 0.37 * ease(t, 2.74, 2.83)) * (1 - ease(t, 3.46, 3.92))
		end
		if close < 0.001 then
			return
		end
		for i, ch in chunks do
			local dt = math.max(0, elapsed - ch.delay)
			local n = ch.n
			local dir = V(n.X, 0, n.Z).Unit
			local pivot = shape(n, first, second) * r
			local fall = ch.lift * dt - 16.5 * dt * dt
			local ground = 0.46 - (cf * pivot).Y
			if fall < ground then
				fall = ground + math.abs(fall - ground) * 0.14 * math.max(0, 1 - dt)
			end
			local travel = dir * ch.speed * dt / (1 + 0.93 * dt) + V(0, fall, 0)
			local spin = CFrame.fromAxisAngle(ch.axis, ch.spin * dt)
			local scale = (1 - 0.32 * ease(dt, 0, 0.31)) * (1 - ease(dt, ch.life * 0.38, ch.life))
			local shift = cf:VectorToObjectSpace(travel)
			ch.point = cf * (pivot + shift)
			if not mesh or not membrane then
				put(flakes[i], cf * (spin + (pivot + shift)), V(1.36, 0.2, 1.1) * scale, if dt > 0 then scale else 0)
			else
				flakes[i].Transparency = 1
				for _, v in ch.vs do
					local p = shape(v.n, first, second) * r
					if dt > 0 then
						p = pivot + shift + spin:VectorToWorldSpace(p - pivot) * scale
						local y = (cf * p).Y
						if y < 0.02 then
							p += cf:VectorToObjectSpace(V(0, 0.02 - y, 0))
						end
					else
						local open = ease(t, 2.5, 2.74)
						p = p:Lerp(pivot, 0.013 * open)
						local k = ease(close, 0.04, 0.98)
						p = V(p.X * (0.88 + 0.12 * k), p.Y * k - r.Y * (1 - k), p.Z * (0.88 + 0.12 * k))
					end
					mesh:SetPosition(v.id, p)
				end
			end
		end
	end

	local ground = disk(nest, "Hyphae", nil, true)
	local function shell(name: string, c: Color3)
		local p = obj(nest, name, c, nil, Enum.Material.SmoothPlastic)
		p.Reflectance = 0.12
		local mesh = p:FindFirstChildOfClass("SpecialMesh") :: SpecialMesh
		return function(cf: CFrame, size: Vector3, alpha: number, col: Color3)
			p.CFrame = world(cf)
			mesh.Scale = size * unit
			p.Transparency = 1 - sat(alpha)
			p.Color = col
		end
	end

	local inside = shell("InnerSac", rose)
	local pulse, bulb = lamp(nest, rose, 10)
	local pop = disk(nest, "Rupture", white)

	local roots = pool(10, function(i)
		local a = i * 2.4
		local path = pool(4, function(j)
			return obj(nest, "Rhizome", rgb(168, 148, 137), nil, Enum.Material.SmoothPlastic)
		end)
		return { a = a, chain = path, len = rng:NextNumber(2.8, 5.3) }
	end)
	local filaments = pool(12, function(i)
		local a = i * 2.4
		return {
			a = a,
			k = rng:NextNumber(-1, 1),
			list = pool(8, function(j)
				return obj(
					nest,
					i % 3 == 0 and "Capillary" or "Silk",
					ivory,
					nil,
					i % 3 == 0 and Enum.Material.Neon or Enum.Material.SmoothPlastic
				)
			end),
		}
	end)
	local bulbs = pool(18, function(i)
		return {
			a = i * 2.4,
			h = rng:NextNumber(0.15, 0.85),
			w = rng:NextNumber(0.07, 0.32),
			p = orb(nest, "Nodule", ivory, Enum.Material.SmoothPlastic),
		}
	end)
	local branches = pool(14, function(i)
		return pool(3, function()
			return obj(nest, "Venule", rose, nil, Enum.Material.SmoothPlastic)
		end)
	end)

	local slime = pool(8, function(i)
		return {
			a = i * 2.4,
			p = pool(4, function()
				return obj(nest, "Thread", rgb(154, 119, 118), nil, Enum.Material.SmoothPlastic)
			end),
			b = orb(nest, "Gland", ivory, Enum.Material.SmoothPlastic),
		}
	end)
	local shadows: { [BasePart]: MeshPart } = {}
	for _, p in D.vis do
		if p:IsA("MeshPart") then
			local q = p:Clone()
			q:ClearAllChildren()
			q.Anchored = true
			q.CastShadow = false
			q.TextureID = ""
			q.Color = rgb(44, 19, 33)
			q.Material = Enum.Material.SmoothPlastic
			q.Name = "Silhouette"
			q.Transparency = 1
			q.Parent = nest
			shadows[p] = q
		end
	end
	local handle = D.m:FindFirstChild("Handle", true)
	local faceMesh = handle and handle:FindFirstChildOfClass("SpecialMesh")
	local colors: { [BasePart]: Color3 } = {}
	for _, p in D.vis do
		colors[p] = p.Color
	end
	-- 破膜后的牵丝、黏液滴和两档孢子
	local strings = pool(10, function(i)
		local thread = pool(4, function(j)
			return obj(
				nest,
				"Mucin",
				i % 4 == 0 and rgb(206, 96, 109) or rgb(223, 195, 172),
				nil,
				Enum.Material.SmoothPlastic
			)
		end)
		return {
			list = thread,
			bead = orb(nest, "Droplet", rgb(233, 195, 169), Enum.Material.SmoothPlastic),
			cut = rnd(0.16, 0.37),
			width = rnd(0.07, 0.15),
		}
	end)
	local mist = pool(5, function(i)
		return disk(nest, "SporeMist", Color3.new(1, 1, 1))
	end)
	local spray = pool(55, function(i)
		local spore = i % 3 ~= 0
		local p = orb(
			nest,
			spore and "Spore" or "Fluid",
			i % 6 == 0 and rose or (spore and rgb(241, 198, 155) or rgb(219, 179, 166)),
			spore and Enum.Material.Neon or Enum.Material.SmoothPlastic
		)
		return {
			p = p,
			v = xz(i * 2.39996) * rnd(4, 16) + V(0, rnd(-3, 10), 0),
			delay = rnd(0, 0.105),
			life = rnd(0.47, 1.05),
			w = rnd(0.034, 0.122),
			spore = spore,
		}
	end)
	local function erupt(t: number, center: Vector3)
		local z = t - 2.755
		for i, d in strings do
			local list, bead, cut, width = d.list, d.bead, d.cut, d.width
			local ch = chunks[math.min(#chunks, 7 + i)]
			local dt = z - ch.delay
			if dt <= 0 or dt > cut + 0.16 or not ch.point then
				for _, p in list do
					if p.Transparency < 1 then
						p.Transparency = 1
					end
				end
				if bead.Transparency < 1 then
					bead.Transparency = 1
				end
			else
				local u = sat(dt / cut)
				local snap = ease(dt, cut, cut + 0.15)
				local from = center + ch.n * (1.9 - 1.45 * u)
				local to = ch.point :: Vector3
				local function pt(x: number)
					return from:Lerp(to, x) + V(0.12 * sin(i * 13), -0.19 - 0.63 * u, 0) * sin(pi * x)
				end
				local alpha = (1 - snap) * ease(dt, 0, 0.034)
				local segCount = #list
				local midSeg = math.floor(segCount / 2)
				for j, p in list do
					local a = (j - 1) / segCount
					local b = j / segCount
					if j <= midSeg then
						a *= 1 - snap
						b *= 1 - snap
					else
						a += snap * (1 - a)
						b += snap * (1 - b)
					end
					line(p, pt(a), pt(b), width * (1 - u * 0.68) * (1 - 0.58 * sin(pi * a)), alpha * 0.88)
				end
				ball(bead, pt(0.8 - 0.44 * u) - V(0, 0.46 * snap, 0), width * (1.1 + u * 0.72), alpha)
			end
		end
		for i, d in spray do
			local p, v, delay, life, w, spore = d.p, d.v, d.delay, d.life, d.w, d.spore
			local dt = z - delay
			local u = sat(dt / life)
			if dt < 0 or u >= 1 then
				if p.Transparency < 1 then
					p.Transparency = 1
				end
			else
				local dist = spore and (1 - math.exp(-dt * 3.8)) * 0.44 or dt / (1 + dt * 0.68)
				local pos = center
					+ v * dist
					+ V(0.19 * sin(i + 9 * dt), spore and dt * 0.48 or -14 * dt ^ 2, 0.18 * cos(i * 3 + dt * 8))
				local speed = v - V(0, dt * 22, 0)
				local alpha = (1 - ease(u, 0.36, 1)) * (spore and 0.72 or 0.95)
				if pos.Y < 0.06 then
					pos = V(pos.X, 0.06, pos.Z)
					alpha *= 0.52
				end
				if spore then
					ball(p, pos, w * (1 - u * 0.53), alpha)
				else
					put(p, C(pos, pos + speed), V(w, w, w * (1 + 4.8 * (1 - u) ^ 3)), alpha)
				end
			end
		end
		for i, r in mist do
			local u = sat((z - 0.02 * i) / 0.76)
			r(
				C(center + xz(i * 2.4) * u * 3.7 + V(0, (i % 3 - 1) * u * 3, 0)) * A(0, 0, i + u),
				4 + u * 6,
				sin(pi * u) ^ 2 * 0.37
			)
		end
	end

	local function nestAt(t: number)
		if t < 0.9 then
			return
		end
		local z = t - 2.77
		local x = sat(z / 0.42)
		local close = ease(t, 1.21, 1.85)
		local grow = ease(t, 0.9, 1.63)
		local shock = hit(t, 1.987, 0.084) * 0.54
			+ hit(t, 2.349, 0.104)
			+ 0.58 * ease(t, 2.33, 2.47) * (1 - ease(t, 2.6, 2.71))
		local drained = ease(t, 2.48, 2.605)
		local life = shock * (1 - drained)
		local first = hit(t, 1.99, 0.105)
		local second = hit(t, 2.36, 0.103) + 0.39 * hit(t, 2.47, 0.082)
		local implode = 1 - 0.19 * ease(t, 2.61, 2.736) + 0.19 * ease(t, 2.736, 2.78)
		local o = V(0, 0.055, -0.64)
		local r = radius * implode * (1 + shock * 0.065)
		local cf = C(o + V(0, r.Y * 0.89, 0)) * A(math.rad(5), math.rad(3), math.rad(6))
		local function surface(a: number, h: number, thick: number)
			local y = h * pi
			local s = sin(y)
			return cf * (shape(V(cos(a) * s, -cos(y), sin(a) * s), first, second) * r * thick)
		end
		local fade = 1 - ease(t, 2.735, 2.81)
		local blood = rgb(104, 30, 52):Lerp(rose, math.min(life, 1)):Lerp(ash, drained)
		local milk = rgb(196, 181, 173):Lerp(rgb(255, 176, 192), life * 0.42):Lerp(ash, 0.72 * drained)
		local burst = hit(t, 2.79, 0.061)
		if faceMesh then
			faceMesh.VertexColor = V(1, 1, 1):Lerp(V(0.14, 0.06, 0.13), close)
		end
		visible(D, (1 - ease(t, 2.66, 2.77)))
		for p, q in shadows do
			local alpha = ease(close, 0.44, 0.96)
			local s = 1 - 0.14 * alpha - 0.21 * ease(t, 2.57, 2.737)
			local centerWorld = world(cf).Position
			q.CFrame = p.CFrame.Rotation + centerWorld + (p.Position - centerWorld) * s
			q.Size = p.Size * s
			q.Transparency = 1 - alpha * (1 - ease(t, 2.68, 2.77))
			p.Transparency = math.max(p.Transparency, alpha)
		end
		for _, p in D.vis do
			p.Color = colors[p]:Lerp(rgb(38, 22, 39), close * 0.88)
		end
		ground(C(o), 13 * (0.22 + 0.78 * grow) * (1 - ease(t, 3.13, 3.94)), grow * (1 - ease(t, 3.1, 3.96)))
		shellAt(t, cf, r, close, drained, first, second)
		inside(
			cf - V(0, r.Y * (1 - close), 0),
			r * V(1.85, 1.89 * close, 1.85),
			fade * close * (if membranePart then 0.105 + life * 0.08 else 0.57),
			if membranePart then blood else milk
		)
		local center = cf.Position
		erupt(t, center)
		bulb.CFrame = world(C(center + V(0, 0, -1.62)))
		pulse.Color = rose:Lerp(white, burst)
		pulse.Brightness = (grow * 0.09 + life * 0.28) * fade + burst * 5.4
		pop(C(center - V(0, 0, 2.68)), 9 + 6 * burst, life * 0.038 + burst)
		for i, d in roots do
			local a, chain, len = d.a, d.chain, d.len
			local length = ease(t, 0.91 + (i % 7) * 0.036, 1.57 + i % 4 * 0.051)
				* (1 - ease(t, 3.01 + i % 3 * 0.093, 3.95))
			local from = o + xz(a) * 0.18
			local chainCount = #chain
			for j, p in chain do
				local to = o + xz(a + 0.22 * sin(i + j * 13)) * (0.18 + length * len * j / chainCount) + V(0, 0.04, 0)
				line(p, from, to, (0.074 - j * 0.012) * length, length * 0.66)
				from = to
			end
		end
		for i, d in filaments do
			local a, k, list = d.a, d.k, d.list
			local height = ease(t, 1.06 + 0.14 * (i % 4), 1.63 + 0.054 * (i % 5))
			local function pt(u: number)
				local b = a + k * 1.6 * u + 0.092 * sin(u * 13 + i)
				local pos = surface(b, u, 1.012)
				return (o + xz(a) * 3.6):Lerp(pos, math.min(1, height * 1.65))
			end
			local listCount = #list
			for j, p in list do
				local u = (j - 1) / listCount
				local active = sat((height - u) * listCount)
				local vein = i % 3 == 0
				p.Color = vein and blood:Lerp(white, hit(u, life * 0.63, 0.09) * life * 0.5) or milk
				line(
					p,
					pt(u),
					pt(u + active / listCount),
					(vein and 0.042 or 0.022 + 0.014 * sin(i * 7) ^ 2) * (1 + 0.23 * sin(j * 7 + i)),
					active * fade * (vein and 0.69 or 0.47)
				)
			end
		end
		for i, d in bulbs do
			local a, h, w, p = d.a, d.h, d.w, d.p
			p.Color = i % 5 == 0 and blood or milk
			ball(p, surface(a, h, 1.008), w * (0.64 + life * 0.32), sat((close - h) * 5) * fade * 0.59)
		end
		for i, list in branches do
			local strand = filaments[((i - 1) % #filaments) + 1]
			local a, k = strand.a, strand.k
			local h = 0.26 + (i % 5) * 0.109
			local function pt(j: number)
				local u = h + 0.034 * j
				return surface(
					a + k * 1.6 * h + 0.092 * sin(h * 13 + i % 6 * 3) + (-1) ^ i * (0.096 * j + 0.037 * sin(j * 9)),
					u,
					1.025
				)
			end
			for j, p in list do
				p.Color = blood
				line(p, pt(j - 1), pt(j), 0.054 - j * 0.009, close * fade * 0.82)
			end
		end
		for _, e in fractures do
			for j, p in e.lines do
				local alpha = ease(t, e.time + 0.014 * j, e.time + 0.049 + 0.014 * j) * (1 - ease(t, 2.76, 2.825))
				p.Color = rose:Lerp(white, ease(t, 2.52, 2.735))
				local a = cf * (shape(e.path[j], first, second) * r * 1.009)
				local b = cf * (shape(e.path[j + 1], first, second) * r * 1.009)
				line(p, a, a:Lerp(b, alpha), 0.016 + 0.024 * drained, alpha * 0.88)
			end
		end
		for i, d in slime do
			local a, p, b = d.a, d.p, d.b
			local w = sat((t - 1.12 - i % 4 * 0.071) / 0.39)
			local from = o + xz(a) * (3.6 + 0.94 * sin(i * 63) ^ 2)
			local to = surface(a + 0.1, 0.38 + 0.09 * cos(i), 1) + xz(a) * x * 3 + V(0, x * (3 + i % 5) - x * x * 10, 0)
			local alpha = w * (1 - ease(t, 2.78 + i % 3 * 0.05, 3.09))
			local function sag(u: number)
				return from:Lerp(to, w * u) + xz(a) * (0.19 * sin(u * pi) * cos(i)) + V(0, -0.43 * w * sin(pi * u), 0)
			end
			local slimeSegCount = #p
			for j, seg in p do
				local t1 = j / slimeSegCount
				line(
					seg,
					sag((j - 1) / slimeSegCount),
					sag(t1),
					(0.026 + 0.064 * t1 ^ 5 + 0.032 * (1 - t1) ^ 5) * (1 - x),
					alpha * 0.74
				)
			end
			ball(b, sag(0.49 + 0.27 * sin(i * 3) - 0.08 * x), 0.078, alpha * 0.8)
		end
	end

	return nestAt
end

function Death.start(model: Model, track: AnimationTrack?, kind: string, ground: CFrame): Playback?
	local isB = kind == "MonsterB"
	local template = ModelTemplates.FindEffect(kind .. "Death")
	local root = model:FindFirstChild("RootPart")
	if not template or not root or not root:IsA("BasePart") then
		return nil
	end
	local stage: Stage = {
		origin = ground - V(0, root.Size.Y * 0.5, 0),
		scale = model:GetScale() / (if isB then 0.89 else 2.14),
		template = template,
		fx = template:Clone(),
		disposed = false,
		mesh = nil,
	}
	stage.fx:ClearAllChildren()
	local rig: Rig = { m = model, vis = {}, b = {} }
	for _, p in model:GetDescendants() do
		if p:IsA("Bone") then
			rig.b[p.Name] = p
		elseif p:IsA("BasePart") then
			p.CanQuery = false
			p.CanTouch = false
			p.CanCollide = false
			if p.Name == "AttackHitRange" or p.Name == "AttackTriggerRange" then
				p.Transparency = 1
			end
			if p.Transparency < 1 then
				table.insert(rig.vis, p)
			end
		elseif p:IsA("Highlight") or p:IsA("Light") or p:IsA("ParticleEmitter") or p:IsA("Trail") or p:IsA("Beam") then
			(p :: Instance & { Enabled: boolean }).Enabled = false
		end
	end
	local function dispose()
		if stage.disposed then
			return
		end
		stage.disposed = true
		stage.fx:Destroy()
		if stage.mesh then
			stage.mesh:Destroy()
			stage.mesh = nil
		end
	end
	local ok, render = pcall(bind, stage, rig, isB)
	if not ok then
		dispose()
		warn("Death FX bind failed", render)
		return nil
	end
	model:SetAttribute("ItemId", nil)
	model:SetAttribute("MonsterKind", nil)
	model:PivotTo(ground)
	if track then
		track.Priority = Enum.AnimationPriority.Action4
		track.Looped = false
		track:Play(0.045)
	end
	stage.fx.Parent = model.Parent
	local start = os.clock()
	local last = -1
	local function update(now: number): boolean
		local t = now - start
		if stage.disposed or not stage.fx.Parent or not model.Parent or t >= (if isB then 2.8 else 4) then
			return false
		end
		if t - last < 1 / 65 then
			return true
		end
		last = t
		if track and track.IsPlaying and track.Length > 0 and math.abs(track.TimePosition - t) > 0.1 then
			track.TimePosition = math.min(track.Length, t)
		end
		local success, message = pcall(function()
			render(t)
			return true
		end)
		if not success then
			warn("Death FX update failed", message)
			return false
		end
		return true
	end
	return {
		update = update,
		destroy = function()
			if stage.disposed then
				return
			end
			dispose()
			if track then
				track:Stop(0)
				track:Destroy()
			end
			model:Destroy()
		end,
	}
end
return Death
