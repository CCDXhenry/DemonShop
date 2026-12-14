-- 怪物 A 击杀演出：复用已退出战斗的本地模型，驱动深渊、碎岩及余烬，回合重置时统一释放。
--!strict
local ModelTemplates = require(game:GetService("ReplicatedStorage").Scripts.Shared.ModelTemplates)
local Inferno = {}
export type Playback = { update: (number) -> boolean, destroy: () -> () }

local function radial(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

local function ease(value: number): number
	local x = math.clamp(value, 0, 1)
	return x * x * (3 - 2 * x)
end

local layerWidths = { 8.8, 8.4, 6.3 }
local imageOpacity = { 1, 0.72, 0.37 }
local ringWidths = { 6.62, 6.04, 5.18 }
local ringOpacity = { 0.32, 0.20, 0.13 }

-- 缓存模板引用和固定种子的轨道参数，逐帧不创建实例。
local function bindRift(fx: Model, origin: Vector3, scale: number): (number) -> ()
	local rng = Random.new(981)
	local layers: { BasePart } = {}
	local images: { ImageLabel } = {}
	local rings: { BasePart } = {}
	local meshes: { SpecialMesh } = {}
	for i, name in { "Bed1", "Flow2", "Flow3" } do
		local layer = fx:FindFirstChild(name) :: BasePart
		layers[i] = layer
		images[i] = layer:FindFirstChildWhichIsA("ImageLabel", true) :: ImageLabel
		local ring = fx:FindFirstChild("Vortex" .. i) :: BasePart
		rings[i] = ring
		meshes[i] = ring:FindFirstChildOfClass("SpecialMesh") :: SpecialMesh
	end
	local light = layers[1]:FindFirstChildOfClass("PointLight") :: PointLight
	local smoke = layers[1]:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter
	light.Range *= scale
	local rocks: { { part: BasePart, angle: number, radius: number, width: number, tilt: number } } = {}
	local embers: { { part: BasePart, seed: number, radius: number, height: number, speed: number } } = {}
	for i = 1, 32 do
		rocks[i] = {
			part = fx:FindFirstChild("Basalt" .. i) :: BasePart,
			angle = i * 2.39996,
			radius = rng:NextNumber(2.98, 3.55),
			width = rng:NextNumber(0.14, 0.58),
			tilt = rng:NextNumber(-0.5, 0.55),
		}
	end
	for i = 1, 64 do
		embers[i] = {
			part = fx:FindFirstChild("Infall" .. i) :: BasePart,
			seed = rng:NextNumber(),
			radius = rng:NextNumber(2.8, 4.9),
			height = rng:NextNumber(0.6, 3.7),
			speed = rng:NextNumber(0.65, 1.25),
		}
	end
	return function(t: number)
		-- 两次加速分别对应身体下沉与最后一只手被吞没。
		local s = ease((t - 0.025) / 0.41) * (1 - ease((t - 1.97) / 0.41))
		local surge = ease((t - 1.06) / 0.32) + ease((t - 1.81) / 0.18)
		local b = scale * math.max(0.002, s * (1 + 0.016 * math.sin(t * 22) + 0.034 * surge))
		local spin = t * 1.4 + surge * 0.47
		for i, p in layers do
			local w = layerWidths[i] * b
			p.Size = Vector3.new(w, 0.012, w)
			p.CFrame = CFrame.new(origin + Vector3.yAxis * (i * 0.012)) * CFrame.Angles(0, spin * (i - 1), 0)
			images[i].ImageTransparency = 1 - s * imageOpacity[i]
		end
		light.Brightness = s * (2.8 + math.sin(t * 26) * 0.4 + 6 * math.exp(-((t - 1.98) / 0.085) ^ 2))
		smoke.Rate = math.floor(s * (24 + surge * 12))
		for i, p in rings do
			local w = ringWidths[i] * b * (1 - 0.08 * surge)
			p.CFrame = CFrame.new(origin + Vector3.yAxis * (0.12 * b)) * CFrame.Angles(0, spin * (0.65 + i * 0.38), 0)
			meshes[i].Scale = Vector3.new(w / 556, (0.24 + 0.13 * math.sin(t * 9 + i)) * b / 36, w / 556)
			p.Transparency = 1 - s * ringOpacity[i]
		end
		for i, rock in rocks do
			local p = rock.part
			local u = (t * 0.9 + i * 0.347) % 1
			local moving = i % 3 == 0
			local h = if moving then math.sin(u * math.pi) * (0.73 + surge * 0.45) else 0
			local size = rock.width * b * (if moving then math.sin(math.pi * u) ^ 0.65 else 1)
			local angle = rock.angle - (if moving then u * u * 2.4 else 0)
			local radius = rock.radius * b * (if moving then 1 - u * u else 1)
			p.Size = Vector3.new(size * 1.44, size * 0.83, size * 0.74)
			p.Transparency = 1 - s
			p.CFrame = CFrame.new(origin + radial(angle) * radius + Vector3.yAxis * (h * b))
				* CFrame.Angles(rock.tilt + h, rock.angle, rock.tilt - h)
		end
		for i, spark in embers do
			local p = spark.part
			local u = (spark.seed + t * spark.speed + surge * 0.13) % 1
			local a = i * 2.4 - u * 2.85
			local size = 0.042 * b * (1 - u * 0.76)
			local pos = origin
				+ radial(a) * spark.radius * b * (1 - u ^ 0.99)
				+ Vector3.yAxis * (b * (0.1 + spark.height * (1 - u) * (0.53 + math.sin(u * 3))))
			p.Transparency = 1 - s * math.sin(math.pi * u) ^ 0.65
			p.Size = Vector3.new(size, size, size * (2 + i % 6))
			p.CFrame = CFrame.lookAt(pos, pos + radial(a - 2.12) - Vector3.yAxis * (0.25 + u * 0.8))
		end
	end
end

function Inferno.start(model: Model, track: AnimationTrack?): Playback?
	local template = ModelTemplates.FindEffect("MonsterAInferno")
	local root = model:FindFirstChild("RootPart")
	if not template or not root or not root:IsA("BasePart") then
		return nil
	end
	local base = model:GetAttribute("BaseScale")
	local scale = if typeof(base) == "number" and base > 0 then model:GetScale() / base else 1
	local pivot = model:GetPivot()
	local origin = root.Position + Vector3.yAxis * (0.032 - root.Size.Y * 0.5)
	local fx = template:Clone()
	local render = bindRift(fx, origin, scale)
	render(0)
	fx.Parent = model.Parent
	model:SetAttribute("ItemId", nil)
	model:SetAttribute("MonsterKind", nil)
	for _, v in model:GetDescendants() do
		if v:IsA("BasePart") then
			v.CanQuery = false
			if v.Name == "AttackHitRange" or v.Name == "AttackTriggerRange" then
				v.Transparency = 1
			end
		elseif v:IsA("Highlight") or v:IsA("Light") or v:IsA("ParticleEmitter") or v:IsA("Trail") or v:IsA("Beam") then
			(v :: Instance & { Enabled: boolean }).Enabled = false
		end
	end
	if track then
		track.Priority = Enum.AnimationPriority.Action4
		track.Looped = false
		track:Play(0.06)
	end
	local start = os.clock()
	local removed = false
	local smokePending = true
	local fallback = false
	local function removeBody()
		if removed then
			return
		end
		removed = true
		if track then
			track:Stop(0)
			track:Destroy()
		end
		model:Destroy()
	end
	local function update(now: number): boolean
		local t = now - start
		if not fx.Parent or t >= 3.22 then
			return false
		end
		if not removed then
			-- 动画结束前释放模型，防止还原站姿。资源未就绪时用整体下沉兜底。
			if t >= 1.99 then
				removeBody()
			elseif track and track.Length > 0 and track.IsPlaying then
				if fallback then
					model:PivotTo(pivot)
					fallback = false
				end
				if math.abs(track.TimePosition - t) > 0.1 then
					track.TimePosition = t
				end
			else
				fallback = true
				model:PivotTo(
					pivot - Vector3.yAxis * (scale * (2.6 * ease((t - 0.3) / 0.48) + 9 * ease((t - 1.04) / 0.62)))
				)
			end
		end
		if t < 2.4 then
			render(t)
		elseif smokePending then
			render(2.4)
			smokePending = false
		end
		return true
	end
	return {
		update = update,
		destroy = function()
			removeBody()
			fx:Destroy()
		end,
	}
end
return Inferno
