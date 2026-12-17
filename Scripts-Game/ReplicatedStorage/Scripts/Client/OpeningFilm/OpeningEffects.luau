-- 法阵实景局部照明、龙眼与金色灵魂，镜头切换时按绝对秒数重建画面。
--!strict
local V = Vector3.new
local up = Vector3.yAxis
local gold = Color3.fromRGB(255, 192, 66)
local coreGold = Color3.fromRGB(255, 246, 210)
local outerGold = Color3.fromRGB(255, 168, 38)
local red = Color3.fromRGB(255, 23, 14)
local Actors = require(script.Parent.OpeningActors)
local ease = Actors.ease
local focus = V(50.5, 8.2, 11.24)
local function glow(p: BasePart, c: Color3): PointLight
	local l = Instance.new("PointLight", p)
	l.Color = c
	l.Range = 12
	l.Brightness = 2
	l.Shadows = false
	return l
end
local function ball(parent: Folder): Part
	local b = Instance.new("Part")
	b.Name = "Soul"
	b.Anchored = true
	b.CanCollide = false
	b.CanQuery = false
	b.CanTouch = false
	b.Shape = Enum.PartType.Ball
	b.Material = Enum.Material.Neon
	b.Color = Color3.fromRGB(255, 173, 25)
	b.Size = V(0.1, 0.1, 0.1)
	b.Transparency = 1
	b.Parent = parent
	return b
end
local function emitter(p: Part, mist: boolean): ParticleEmitter
	local e = Instance.new("ParticleEmitter", p)
	e.Texture = if mist
		then "rbxasset://textures/particles/smoke_main.dds"
		else "rbxasset://textures/particles/sparkles_main.dds"
	e.LightEmission = if mist then 0 else 0.92
	e.Color = if mist then ColorSequence.new(Color3.fromRGB(20, 10, 28)) else ColorSequence.new(coreGold, gold)
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.24, if mist then 0.54 else 0.24),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Size = NumberSequence.new(if mist then 6 else 0.18, if mist then 12 else 0.02)
	e.Lifetime = if mist then NumberRange.new(1.4, 2.4) else NumberRange.new(0.26, 0.6)
	e.Speed = if mist then NumberRange.new(1, 3) else NumberRange.new(1.2, 3.2)
	e.SpreadAngle = Vector2.new(180, 180)
	e.RotSpeed = NumberRange.new(-55, 55)
	e.Rate = (if mist then 15 else 32) * (if game:GetService("UserInputService").TouchEnabled then 0.56 else 1)
	return e
end
local function souls(parent: Folder, cast: any, key: Part)
	local cores: { any } = {}
	for i, a in cast.team do
		local p = ball(parent)
		p.Color = coreGold
		local halo = ball(parent)
		halo.Name = "SoulHalo"
		halo.Color = gold
		local outer = ball(parent)
		outer.Name = "SoulOuter"
		outer.Color = outerGold
		local anchor = Instance.new("Attachment", p)
		local other = Instance.new("Attachment", key)
		local topAtt = Instance.new("Attachment", p)
		topAtt.Position = V(0, 0.28, 0)
		local botAtt = Instance.new("Attachment", p)
		botAtt.Position = V(0, -0.28, 0)
		local trail = Instance.new("Trail", p)
		trail.Attachment0 = topAtt
		trail.Attachment1 = botAtt
		trail.Lifetime = 0.42
		trail.MinLength = 0.06
		trail.LightEmission = 1
		trail.WidthScale = NumberSequence.new(1, 0.08)
		trail.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, coreGold),
			ColorSequenceKeypoint.new(0.45, gold),
			ColorSequenceKeypoint.new(1, outerGold),
		})
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.24),
			NumberSequenceKeypoint.new(0.45, 0.58),
			NumberSequenceKeypoint.new(1, 1),
		})
		trail.Enabled = false
		local thread = Instance.new("Beam", p)
		thread.Attachment0 = anchor
		thread.Attachment1 = other
		thread.FaceCamera = true
		thread.Width0 = 0.055
		thread.Width1 = 0.018
		thread.CurveSize0 = 0.45
		thread.CurveSize1 = -0.35
		thread.LightEmission = 1
		thread.Color = ColorSequence.new(coreGold, gold)
		thread.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.16),
			NumberSequenceKeypoint.new(0.55, 0.34),
			NumberSequenceKeypoint.new(1, 0.7),
		})
		local thread2 = Instance.new("Beam", p)
		thread2.Attachment0 = anchor
		thread2.Attachment1 = other
		thread2.FaceCamera = true
		thread2.Width0 = 0.032
		thread2.Width1 = 0.01
		thread2.CurveSize0 = -0.55
		thread2.CurveSize1 = 0.48
		thread2.LightEmission = 1
		thread2.Color = ColorSequence.new(gold, outerGold)
		thread2.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.38),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		table.insert(cores, {
			p = p,
			halo = halo,
			outer = outer,
			topAtt = topAtt,
			botAtt = botAtt,
			trail = trail,
			l = glow(p, gold),
			e = emitter(p, false),
			thread = thread,
			thread2 = thread2,
			other = other,
		})
	end
	return cores
end
local function draw(c: any, p: Vector3, scale: number, t: number, i: number, enabled: boolean, moving: boolean)
	local pulse = 1 + 0.1 * math.sin(t * 7 + i)
	local active = enabled and scale > 0.04
	c.p.Position = p
	c.p.Size = Vector3.one * math.max(0.04, scale * 0.62)
	c.p.Transparency = if active then 0.08 else 1
	c.halo.Position = p
	c.halo.Size = Vector3.one * math.max(0.05, scale * 1.42 * pulse)
	c.halo.Transparency = if active then 0.64 + 0.08 * math.sin(t * 7 + i) else 1
	c.outer.Position = p
	c.outer.Size = Vector3.one * math.max(0.06, scale * 2.15 * pulse)
	c.outer.Transparency = if active then 0.85 else 1
	c.topAtt.Position = V(0, 0.34 * math.max(0.1, scale), 0)
	c.botAtt.Position = V(0, -0.34 * math.max(0.1, scale), 0)
	c.trail.Enabled = active and scale > 0.12 and moving
	c.l.Brightness = if active then scale * 0.82 else 0
	c.e.Enabled = enabled and scale > 0.08
end
local function new(parent: Folder, cast: any, camera: Camera, clean: (() -> ()) -> ()): any
	local color = Instance.new("ColorCorrectionEffect", camera)
	local bloom = Instance.new("BloomEffect", camera)
	bloom.Size = 32
	bloom.Threshold = 0.9
	local dof = Instance.new("DepthOfFieldEffect", camera)
	dof.InFocusRadius = 4
	dof.FarIntensity = 0.25
	dof.NearIntensity = 0.12
	clean(function()
		color:Destroy()
		bloom:Destroy()
		dof:Destroy()
	end)
	local district = workspace:FindFirstChild("NeonContractDistrict") :: Instance
	local dragon = assert(district:FindFirstChild("summoning")):FindFirstChild("Skeleton Dragon", true) :: Model
	local eyes: { any } = {}
	for _, v in dragon:GetChildren() do
		if v:IsA("MeshPart") and (v.Name == "Head" or v.Name == "Mandibula") then
			local oldColor, texture = v.Color, v.TextureID
			v.TextureID = ""
			v.Color = Color3.fromRGB(49, 36, 55)
			clean(function()
				v.Color = oldColor
				v.TextureID = texture
			end)
		end
	end
	for _, v in dragon:GetChildren() do
		if v.Name ~= "Eye" or not v:IsA("BasePart") then
			continue
		end
		local copy = v:Clone()
		copy:ClearAllChildren()
		copy.Anchored = true
		copy.CanCollide = false
		copy.CanTouch = false
		copy.CanQuery = false
		copy.Color = red
		copy.Parent = parent
		local old = v.LocalTransparencyModifier
		v.LocalTransparencyModifier = 1
		clean(function()
			v.LocalTransparencyModifier = old
		end)
		table.insert(eyes, { p = copy, original = v.Position, l = glow(copy, red) })
	end
	local haze = ball(parent)
	haze.Size = V(3, 7, 19)
	haze.Position = V(63, 7, 11)
	local mist = emitter(haze, true)
	local key = ball(parent)
	key.Position = V(51, 6, 9)
	local fill = glow(key, Color3.fromRGB(169, 181, 255))
	fill.Range = 20
	local impactRing = Instance.new("Part")
	impactRing.Name = "SoulImpactRing"
	impactRing.Shape = Enum.PartType.Cylinder
	impactRing.Material = Enum.Material.Neon
	impactRing.Color = coreGold
	impactRing.Anchored = true
	impactRing.CanCollide = false
	impactRing.CanQuery = false
	impactRing.CanTouch = false
	impactRing.Transparency = 1
	impactRing.Size = V(0.08, 0.5, 0.5)
	impactRing.Parent = parent
	local cores = souls(parent, cast, key)
	local function sample(t: number, _ending: number, enabled: boolean): Vector3
		local lt = Actors.openingLegacyTime(t)
		local final = ease(lt, 17.24, 30.29)
		local power = (
			ease(lt, 0.7, 1.67) * (1 - ease(lt, 6, 8))
			+ 0.78 * ease(lt, 10.57, 10.9) * (1 - ease(lt, 11, 11.65))
			+ ease(lt, 17.17, 17.85)
		) * (if enabled then 1 else 0)
		local hit = math.exp(-math.abs(lt - 8.08) * 10)
		color.Enabled = enabled
		bloom.Enabled = enabled
		dof.Enabled = enabled
		color.Brightness = -0.045 - 0.055 * power + 0.12 * hit
		color.Contrast = 0.035 + 0.04 * power
		color.Saturation = -0.18
		color.TintColor = Color3.fromRGB(255, 220 - power * 49, 226 - power * 55)
		bloom.Intensity = 0.23 + hit * 0.55 + 0.15 * power
		fill.Brightness = if enabled then 0.48 + hit * 0.5 else 0
		mist.Enabled = enabled and (lt < 11.6 or lt >= 17.1)
		for _, eye in eyes do
			local p = eye.p
			local pulse = 1 + 0.1 * math.sin(13 * t) + 0.06 * math.sin(23 * t)
			local size = (0.46 + 0.27 * power + final * 0.68) * pulse
			p.Position = eye.original + V(-0.16 - final * 2.8, 0, (eye.original.Z - 11.24) * final * 0.67)
			p.Size = V(size, size * math.max(0.04, power), size * 1.16)
			p.Transparency = 1 - math.min(1, power * 1.4)
			eye.l.Range = 4
			eye.l.Brightness = power * (1.1 + final) * pulse
		end
		local target: Vector3 = cast.doll.torso.Position
		local dive = math.clamp((lt - 7.02) / 1.1, 0, 1) ^ 2
		local main = focus:Lerp(target, dive) + V(1.6, 1.1, 0) * math.sin(dive * math.pi)
		if enabled and lt >= 7.98 and lt <= 8.58 then
			local ringU = ease(lt, 7.98, 8.58)
			local dia = 0.6 + 6.4 * ringU
			impactRing.CFrame = CFrame.new(target) * CFrame.Angles(0, 0, math.rad(90))
			impactRing.Size = V(0.08, dia, dia)
			impactRing.Transparency = 0.3 + 0.7 * ringU
		else
			impactRing.Transparency = 1
		end
		for i, a in cast.team do
			local c = cores[i]
			local chest: Vector3 = a.torso.Position
			local q = lt - (i - 1) * 0.085
			local rise = ease(q, 2.42, 4.46)
			local merge = ease(lt, 4.41, 6.59)
			local phase = i * math.pi * 2 / #cast.team + merge * 4
			local soulTop = Actors.teamPosition(i, #cast.team) + V(0, 6.7, 0)
			local start = chest:Lerp(soulTop, rise)
			local orbit = V(math.sin(phase) * 2, 0.35, math.cos(phase) * 2) * math.sin(merge * math.pi)
			local p: Vector3 = start:Lerp(main, merge) + orbit
			local scale = ease(q, 2, 3.6)
				* (1 - ease(lt, 8.03, 8.38))
				* (if i == 1 then 0.83 + merge * 0.46 else 0.74 * (1 - ease(lt, 6.3, 6.65)))
			draw(c, p, scale, t, i, enabled, q > 2.4 and lt < 8.18)
			local threadOn = enabled and q > 2.4 and q < 4.13
			c.thread.Enabled = threadOn
			c.thread2.Enabled = threadOn
			local hand = a.model:FindFirstChild("RightHand")
			c.other.WorldPosition = if hand and q > 3.46 then hand.Position else chest
		end
		return main
	end
	return { sample = sample, dof = dof, eyes = eyes, mist = mist, cores = cores, color = color, bloom = bloom, fill = fill }
end
return { new = new, ball = ball, emitter = emitter, draw = draw }
