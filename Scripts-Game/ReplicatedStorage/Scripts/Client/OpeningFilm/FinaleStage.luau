-- 通关实景效果：龙骨、契约、分魂、光门与晨光，全程客户端回收。
--!strict
local Lighting = game:GetService("Lighting")
local Models = require(game.ReplicatedStorage.Scripts.Shared.ModelTemplates)
local Effects = require(script.Parent.OpeningEffects)
local Actors = require(script.Parent.OpeningActors)
local ease = Actors.ease
local V = Vector3.new
local X, Y, Z = Vector3.xAxis, Vector3.yAxis, Vector3.zAxis
local C = CFrame.new
local R = CFrame.Angles
local gold = Color3.fromRGB(255, 191, 62)
local red = Color3.fromRGB(255, 20, 34)
local function setup(
	holder: Folder,
	cast: any,
	fx: any,
	clean: (() -> ()) -> (),
	street: Vector3,
	altar: Vector3,
	output: Vector3,
	lane: (number, number) -> number,
	shot: (number) -> number
)
	local kit = assert(Models.FindEffectInstance("FinaleSanctum"))
	local function copy(name: string): any
		local v = assert(kit:FindFirstChild(name)):Clone()
		v.Parent = holder
		return v
	end
	local rings = { copy("Outer"), copy("Runes"), copy("Inner"), copy("Horizon") }
	local pieces: { any } = {}
	for i, m in rings do
		pieces[i] = {}
		for _, p in m:GetChildren() do
			table.insert(pieces[i], { p, p.Color, p.Transparency })
		end
	end
	local shards: { any } = {}
	for i = 1, 40 do
		shards[i] = copy("Shard")
	end
	local chains: { any } = {}
	for i = 1, 9 do
		local a, b = copy("Node"), copy("Node")
		local beam = a.Ribbon
		beam.Attachment0 = a.Attachment
		beam.Attachment1 = b.Attachment
		beam.Color = ColorSequence.new(if i <= 5 then red else gold)
		b.Ribbon.Enabled = false
		chains[i] = { a, b, beam }
	end
	local dragon = workspace.NeonContractDistrict.summoning:FindFirstChild("Skeleton Dragon", true) :: Model
	local head = dragon:FindFirstChild("Head") :: BasePart
	local jaw = dragon:FindFirstChild("Mandibula") :: BasePart
	local neck = dragon:FindFirstChild("Cuello") :: BasePart
	local h, j, k = head.CFrame, jaw.CFrame, neck.CFrame
	local clock = Lighting.ClockTime
	local ambient, outdoor, fog = Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.FogEnd
	local bright = Lighting.Brightness
	clean(function()
		head.CFrame = h
		jaw.CFrame = j
		neck.CFrame = k
		Lighting.ClockTime = clock
		Lighting.Brightness = bright
		Lighting.Ambient = ambient
		Lighting.OutdoorAmbient = outdoor
		Lighting.FogEnd = fog
	end)
	local stormPart = Effects.ball(holder)
	stormPart.Position = street + V(22, 14, 0)
	stormPart.Size = V(10, 4, 26)
	fx.mist.Rate = 3
	fx.mist.Transparency = NumberSequence.new(0.86, 1)
	local storm = Effects.emitter(stormPart, true)
	storm.Size = NumberSequence.new(12, 19)
	-- 逆光从骨骼侧面照出轮廓，避免黑雾把龙头和下颚压成单色。
	local rim = copy("Node")
	rim.Ribbon.Enabled = false
	local light = Instance.new("PointLight", rim)
	light.Color = Color3.fromRGB(255, 172, 103)
	light.Range = 21
	local sky = Lighting:FindFirstChildOfClass("Sky")
	local moon = if sky then sky.MoonAngularSize else 0
	clean(function()
		if sky then
			sky.MoonAngularSize = moon
		end
	end)
	local team = cast.team
	local seals: { any } = {}
	for i = 1, #team do
		local m = copy("Runes")
		m:ScaleTo(0.081)
		m:PivotTo(C(0, -120, 0))
		seals[i] = { m, m:GetChildren(), false }
	end
	local lights: { any } = {}
	for _, item in workspace.NeonContractDistrict:GetDescendants() do
		if item:IsA("Light") and item.Parent and item.Parent:IsA("BasePart") then
			local p = item.Parent.Position
			if p.Y > 20 and math.abs(p.Z + 67) < 35 and math.abs(p.X) < 55 then
				table.insert(lights, { item, item.Brightness, math.abs(p.X) / 55 })
			end
		end
	end
	clean(function()
		for _, pair in lights do
			if pair[1].Parent then
				pair[1].Brightness = pair[2]
			end
		end
	end)

	local ghosts: { any } = {}
	local ghostOwners: { any } = {}
	local function spirit(i: number, a: any)
		if ghosts[i] then
			for _, pair in ghosts[i] do
				if pair[1].Parent then
					pair[1]:Destroy()
				end
			end
		end
		local parts: { any } = {}
		for _, p in a.parts do
			if p.Parent == a.model and p.Name ~= "HumanoidRootPart" then
				local v = p:Clone()
				v:ClearAllChildren()
				v.Anchored = true
				v.Material = Enum.Material.Neon
				v.Color = gold
				v.Transparency = 1
				if v:IsA("MeshPart") then
					v.TextureID = ""
				end
				v.Parent = holder
				table.insert(parts, { v, p })
			end
		end
		ghosts[i] = parts
		ghostOwners[i] = a
	end
	local last = -1
	local cache: { any } = {}
	local function showRing(i: number, cf: CFrame, size: number, tint: Color3?, alpha: number)
		local m = rings[i]
		if alpha <= 0.005 then
			if m.Parent then
				m.Parent = nil
			end
			return
		end
		if not m.Parent then
			m.Parent = holder
		end
		if math.abs(m:GetScale() - size) > 0.002 then
			m:ScaleTo(math.max(0.01, size))
		end
		m:PivotTo(cf)
		if cache[i] and cache[i].alpha == alpha and cache[i].tint == tint then
			return
		end
		cache[i] = {alpha=alpha,tint=tint}
		for _, pair in pieces[i] do
			pair[1].Transparency = 1 - (1 - pair[3]) * alpha
			pair[1].Color = tint or pair[2]
		end
	end
	clean(function()
		for _, m in rings do
			m:Destroy()
		end
	end)
	fx.sample = function(t: number, _ending: number, enabled: boolean): Vector3
		local lt = Actors.finaleLegacyTime(t)
		local dawn = ease(lt, 14.5, 16.6)
		local hard = math.abs(t - last) > 0.3 or shot(t) ~= shot(last)
		last = t
		local force = if enabled then 1 else 0
		local burst = math.exp(-math.abs(lt - 8.55) * 6)
		Lighting.ClockTime = if enabled then 3.5 + 5.9 * dawn else clock
		Lighting.Brightness = if enabled
			then 1.2 + 1.6 * dawn - 1.1 * ease(lt, 3.18, 3.61) * (1 - ease(lt, 4.12, 4.7))
			else bright
		Lighting.Ambient = ambient:Lerp(Color3.fromRGB(165, 157, 147), dawn * force)
		Lighting.OutdoorAmbient = outdoor:Lerp(Color3.fromRGB(179, 174, 158), dawn * force)
		Lighting.FogEnd = fog + (1600 - fog) * dawn * force
		fx.color.Enabled = enabled
		fx.bloom.Enabled = enabled
		fx.dof.Enabled = enabled
		fx.color.TintColor = Color3.fromRGB(213, 197, 239):Lerp(Color3.fromRGB(255, 242, 216), dawn)
		fx.color.Brightness = -0.04 + 0.105 * dawn + 0.22 * burst + 0.14 * math.exp(-math.abs(lt - 13.53) * 7)
		fx.color.Saturation = -0.14 + 0.33 * dawn
		fx.bloom.Intensity = 0.28 + 0.25 * dawn + 0.6 * burst
		fx.fill.Brightness = force * (0.72 + burst * 4)
		if sky then
			sky.MoonAngularSize = moon * (1 - dawn * force)
		end
		for _, pair in lights do
			local fade = ease(lt, 14.5 + pair[3], 14.86 + pair[3])
			pair[1].Brightness = pair[2] * (1 - force * fade)
		end
		fx.mist.Enabled = enabled and lt >= 3.5 and lt < 8.8
		storm.Enabled = enabled and lt >= 10 and lt < 14.5
		if not enabled or lt < 10 or lt >= 17 then
			storm:Clear()
		elseif storm.Enabled and hard then
			storm:Emit(18)
		end
		local lift = ease(lt, 4.45, 5.3) * (1 - ease(lt, 5.3, 5.86))
		local attack = ease(lt, 5.28, 5.86) * (1 - ease(lt, 8.44, 8.84))
		local recoil = ease(lt, 8.46, 8.83) * (1 - ease(lt, 8.83, 10.14))
		local pivot = V(70, 10, 11.24)
		local delta = C(pivot + V(-3 * attack + 1.7 * recoil, lift - attack + recoil, 0))
			* R(0, 0, 0.12 * attack - 0.2 * lift - 0.32 * recoil)
			* C(-pivot)
		head.CFrame = delta * h
		neck.CFrame = CFrame.identity:Lerp(delta, 0.42) * k
		local hinge = V(68, 7, 11.24)
		local gape = ease(lt, 4.83, 5.04) * (1 - ease(lt, 5.04, 5.36))
			+ 0.94 * ease(lt, 5.42, 5.85) * (1 - ease(lt, 6.35, 7))
			+ 0.76 * recoil
		jaw.CFrame = delta * C(hinge) * R(0, 0, 0.34 * gape) * C(-hinge) * j
		fx.eye = delta * V(62.88, 8.65, 11.24)
		rim.Position = if lt < 4
			then output + V(0, 1, 4)
			elseif lt < 10.1 then fx.eye + V(-4, -1, 4)
			else street + V(4, 6, 0)
		light.Brightness = force
			* (
				if lt < 4
					then 1.5 * (1 - ease(lt, 3.23, 3.56))
					elseif lt < 10.1 then 4.6 + burst * 5
					elseif lt < 16 then 1.3
					else 0
			)
		for _, o in fx.eyes do
			local power = force * ease(lt, 4, 4.55) * (1 - ease(lt, 8.52, 9.5))
			o.p.Position = delta * (o.original - X * 0.22)
			o.p.Size = V(1.08, 0.91 - 0.55 * attack, 1.27)
			o.p.Transparency = 1 - power
			o.l.Brightness = power * (3 + math.sin(t * 22))
		end
		local main = street + V(5, 6, 0)
		if lt < 2 then
			main = cast.doll.root.Position + V(0.7, 0.53, 0)
		elseif lt < 4.08 then
			main = output + V(0, 1.59, 3.9) * ease(lt, 2, 3.4)
		elseif lt < 10.1 then
			main = altar
				+ V(
					6 + 2 * ease(lt, 6.45, 7.41) - 1.6 * ease(lt, 7.5, 8.46),
					4.1 + 1.7 * ease(lt, 6.35, 6.66) + 0.21 * math.sin(t * 6),
					0
				)
		end
		local hero: Vector3 = team[1].root.Position
		for i, link in chains do
			local demon = i <= 5
			local owner = team[i - 5]
			local active = enabled and lt < 8.5 and (if demon then lt > 6.44 else owner ~= nil and lt > 7.36)
			local beam = link[3]
			beam.Enabled = active
			if active then
				local p = i * 2.51 + t * 2.1
				local from: Vector3 = if demon
					then fx.eye + V(-0.74, -1.34, math.sin(p) * 1.55)
					else owner.root.Position + Y * 0.63
				local dest = main + V(0, math.sin(p), math.cos(p)) * (if demon then 0.5 else 0.14)
				link[1].Position = from
				link[2].Position = from:Lerp(dest, if demon then ease(lt, 6.45, 7.01) else ease(lt, 7.36, 7.87))
				link[1].Orientation = V(0, 0, math.deg(p))
				link[2].Orientation = V(0, 0, math.deg(p) + 85)
				beam.CurveSize0 = 1.5 * math.sin(p)
				beam.CurveSize1 = 1.4 * math.cos(p)
				beam.Width0 = if demon then 0.17 + 0.05 * math.sin(35 * t + i) else 0.09
			end
		end
		local portal = lt >= 16.03 and lt < 19.72
		local poster = lt >= 19.72
		local gateOpen = ease(lt, 16.03, 17.37)
		local ringPos = if poster
			then street + V(24, 246, 0)
			elseif portal then street + V(25, 6, 0)
			else V(hero.X, 0.21, hero.Z)
		local base = if poster or portal then C(ringPos) * R(0, math.pi / 2, 0) else C(ringPos) * R(math.pi / 2, 0, 0)
		for i = 1, 4 do
			local alpha, size, tint = 0, 1, nil :: Color3?
			if portal or poster then
				alpha = if poster then (if i == 4 then 0 else 0.58) else gateOpen
				size = if poster then 0.94 else 0.1 + 0.9 * gateOpen
			elseif i < 4 and lt >= 3.28 and lt < 10.1 then
				alpha = ease(lt, 3.28, 3.84) * (1 - ease(lt, 9.45, 10.1))
				size = 0.3 + 0.68 * ease(lt, 3.28, 4)
				tint = red:Lerp(gold, ease(lt, 8.5, 9.46))
			elseif i == 3 and lt >= 14.4 and lt < 16.03 then
				local wave = ease(lt, 14.42, 16.03)
				base = C(street + Y * 0.2) * R(math.pi / 2, 0, 0)
				size = 0.05 + 3.4 * wave
				alpha = 1 - wave
			end
			showRing(i, base * R(0, 0, t * (if i % 2 == 0 then -0.23 else 0.15)), size, tint, force * alpha)
		end
		for i, p in shards do
			local a = i * 2.4
			local radial = V(0.15 * math.sin(i), math.cos(a), math.sin(a))
			p.Transparency = 1
			if enabled and lt >= 8.5 and lt < 10.1 then
				local u = ease(lt, 8.5 + (i % 6) * 0.074, 10.1)
				p.CFrame = C(main + radial * (0.61 + u * 11) - X * u * 5) * R(a + t * 6, a, t * 3)
				p.Size = V(0.18, 0.79, 0.11)
				p.Color = red:Lerp(gold, u)
				p.Transparency = u
			elseif enabled and portal then
				local r = (i - 1) % 20
				p.CFrame = C(street + V(r * 1.27, 0.13, if i > 20 then 3.4 else -3.4)) * R(0, 0, math.pi / 2)
				p.Color = gold
				p.Size = V(0.12, 1.12, 0.075)
				p.Transparency = if r >= 19 * (1 - gateOpen) then 0.36 + 0.25 * math.sin(i + t * 5) else 1
			elseif enabled and poster then
				p.CFrame = C(street + V(25 + i % 5, 240 + (i * 7 + t * 0.73) % 13, math.cos(a) * 12)) * R(t + a, a, t)
				p.Color = gold
				p.Size = V(0.085, 0.38, 0.07)
				p.Transparency = 0.57 + 0.24 * math.sin(t * 2 + a)
			end
		end
		for i, a in team do
			local c = fx.cores[i]
			local q = lt - 0.065 * (i - 1)
			local split = ease(lt, 10.52, 11.46)
			local flight = ease(q, if #team == 1 then 10.52 else 11.4, 12.53)
			local origin = main + Z * lane(i, #team) * 0.85 * split
			local chest: Vector3 = a.root.Position + V(0.27, 0.56, 0)
			local seal = seals[i][1]
			local mark = ease(lt, 7.26, 7.68) * (1 - ease(lt, 9.25, 9.91))
			if mark > 0 and enabled then
				seal:PivotTo(C(chest + X * 0.47) * R(0, math.pi / 2, 0) * R(0, 0, -t * 1.7))
				seals[i][3] = true
				for _, rune in seals[i][2] do
					rune.Color = red:Lerp(gold, ease(lt, 8.58, 9.38))
					rune.Transparency = 1 - mark
				end
			elseif seals[i][3] then
				seals[i][3] = false
				seal:PivotTo(C(0, -120, 0))
			end
			local hands = chest + V(1.48, -0.04, 0)
			if q > 11.5 and q < 13.5 then
				local left = a.model:FindFirstChild("LeftHand")
				local right = a.model:FindFirstChild("RightHand")
				if left and right then
					hands = hands:Lerp((left.Position + right.Position) * 0.5 + Y * 0.38, 0.65)
				end
			end
			local pos = origin:Lerp(hands, flight) + Y * math.sin(math.pi * flight) * 1.28
			pos = pos:Lerp(chest, ease(q, 12.72, 13.5))
			local size = if i == 1 then 1.26 - 0.46 * split else 0.8 * split
			if lt < 2 then
				size *= 0.44 * ease(lt, 0.22, 0.74) * (1 - ease(lt, 1.32, 1.78))
			else
				size *= ease(lt, 2, 2.36) * (1 - ease(q, 13.21, 13.74)) * (1 - 0.71 * ease(lt, 8.15, 8.5) + 0.71 * ease(
					lt,
					8.5,
					8.63
				) + burst * 1.55)
			end
			if hard or not enabled then
				c.trail:Clear()
				c.e:Clear()
			end
			if lt >= 2 and lt < 10 then
				size *= 0.72
			end
			Effects.draw(c, pos, size, t, i, enabled, lt >= 10.52 and lt < 13.44)
			local bind = ease(lt, 6.54, 7.12) * (1 - ease(lt, 8.15, 8.49))
			local stretch =
				V(1 + 0.72 * bind + 0.1 * math.sin(t * 10), 1 - 0.3 * bind, 1 + 0.45 * math.sin(split * math.pi))
			c.halo.Size *= stretch
			c.outer.Size *= stretch
			c.halo.Transparency = 1 - (1 - c.halo.Transparency) * 0.63
			c.outer.Transparency = 1 - (1 - c.outer.Transparency) * 0.5
			c.thread.Enabled = enabled and i > 1 and lt >= 10.52 and lt < 11.41
			c.other.WorldPosition = main
			c.thread2.Enabled = false
			if enabled and (lt >= 16.98 and lt < 19.72 or poster) then
				c.p.Position = if poster then chest + V(-0.6, 1, 0) else chest - X
				c.e.Enabled = true
				c.e.Rate = if poster then 6 else 34
			else
				c.e.Rate = 24
			end
			if lt >= 11.4 and ghostOwners[i] ~= a then
				spirit(i, a)
			end
			if ghosts[i] then
				local glow = ease(q, 11.92, 12.47) * (1 - ease(q, 12.79, 13.52))
				for _, pair in ghosts[i] do
					local part, body = pair[1], pair[2]
					local scale = 0.35 + 0.67 * ease(q, 12.46, 13.5)
					part.Transparency = 1 - force * (0.63 * glow + 0.32 * math.exp(-math.abs(q - 13.55) * 6))
					if part.Transparency < 0.998 then
						part.Size = body.Size * scale
						part.CFrame = C(pos + (body.Position - chest) * scale) * body.CFrame.Rotation
					end
				end
			end
		end
		return main
	end
end
return { setup = setup }
