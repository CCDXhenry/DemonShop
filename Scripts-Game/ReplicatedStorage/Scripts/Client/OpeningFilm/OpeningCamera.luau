-- 十七镜实景分镜，使用世界锚点与演员相对坐标，允许逐镜回放。
--!strict
local V = Vector3.new
local Actors = require(script.Parent.OpeningActors)
local ease = Actors.ease
local cuts = { 0, 2.6, 4.6, 6.1, 7.8, 10.1, 11.6, 13.0, 14.5, 17.3, 18.6, 19.9, 21.2, 23.0, 25.0, 27.0, 29.0 }
local function shot(t: number): number
	for i = #cuts, 1, -1 do
		if t >= cuts[i] then
			return i
		end
	end
	return 1
end
local function film(camera: Camera, cast: any, fx: any, t: number, ending: number, soul: Vector3)
	local i = shot(t)
	local u = ease(t, cuts[i], cuts[i + 1] or ending)
	local lt = Actors.openingLegacyTime(t)
	local hero = cast.team[1]
	local chest: Vector3 = hero.torso.Position
	local doll: Vector3 = cast.doll.torso.Position
	local eye = V(62.88, 8.65, 11.24)
	local pos, target, fov = V(44, 5, 9), eye, 54
	local focus: Vector3? = nil
	if i == 1 then
		pos = V(39.0 + u * 2.2, 6.9 + u * 0.9, 10.2 + u * 0.5)
		target = V(54.0, 6.7, 11.24):Lerp(eye, u)
		fov = 58 - 10 * u
	elseif i == 2 then
		pos = V(53.4 - u * 1.4, 4.3, 1.8 - u * 0.6)
		target = V(44.6, 3.6 + u * 1.2, 11.24)
		fov = 66
	elseif i == 3 then
		pos = chest + V(5.2 - u * 0.5, 1.5, 3.6)
		target = chest:Lerp(chest + V(0.8, 2.2, 1.4), 0.52)
		fov = 48
	elseif i == 4 then
		pos = V(50.2, 12.6 + u * 3.6, 7.6)
		target = V(44.4, 1.8, 11.24)
		fov = 74
	elseif i == 5 then
		pos = V(50.5 + math.sin(u * 1.2) * 8, 9.8, 11.24 - math.cos(u * 1.2) * 8)
		target = V(50.5, 6.2 + u * 1.8, 11.24)
		fov = 66 - 14 * u
	elseif i == 6 then
		pos = soul + V(-3, 1.9, -2.8)
		target = soul:Lerp(doll, 0.24)
		fov = 62 + u * 14
	elseif i == 7 then
		pos = doll + V(-2.2, 2.6, -4.4)
		target = doll
		fov = 49
	elseif i == 8 then
		local hand = cast.doll.model:FindFirstChild("RightHand")
		target = if hand then hand.Position:Lerp(doll, 0.32 + u * 0.5) else doll
		pos = target + V(-0.75, 0.65, 3.4 + u)
		fov = 43
	elseif i == 9 then
		pos = V(60.5, 3.3, 16.2 - u * 0.6)
		target = doll:Lerp(chest, 0.28)
		fov = 53
		focus = doll:Lerp(chest, ease(lt, 9.94, 10.56))
	elseif i == 10 then
		pos = doll + V(-3.8, -0.7, 5.2)
		target = doll
		fov = 62
	elseif i == 11 then
		pos = doll + V(1.55, -1.35, -4.12)
		target = doll - V(0, 1.48, 0)
		fov = 58
	elseif i == 12 then
		pos = V(-71, 22.23, -51 - u * 2)
		target = doll
		fov = 54
	elseif i == 13 then
		pos = V(-81 + u * 4, 24, -66.5)
		target = doll:Lerp(V(-60, 23, -67), u * 0.8)
		fov = 56 + u * 9
	elseif i == 14 then
		pos = V(49.0, 1.65 + u * 1.45, 7.0)
		target = chest + V(0, 0.53, 0)
		fov = 52
	elseif i == 15 then
		pos = chest + V(5.2, 0.9, -1.65)
		target = chest + V(0, 0.34, 0)
		fov = 39
	elseif i == 16 then
		pos = V(38.6 + u * 2.2, 6.7 + u * 1.1, 10.0)
		target = V(44.6, 5.2, 11.24):Lerp(eye, u)
		fov = 60
	else
		pos = V(41.5 + u * 5.5, 7.85 + u * 0.8, 11.24)
		target = eye
		fov = 55 - 26 * u
	end
	local shake = 0.18 * math.exp(-math.abs(lt - 4.82) * 15)
		+ 0.26 * math.exp(-math.abs(lt - 8.06) * 13)
		+ 0.08 * math.exp(-math.abs(lt - 17.68) * 8)
	pos += V(math.sin(t * 97), math.cos(t * 79), 0) * shake
	camera.CFrame = CFrame.lookAt(pos, target)
	camera.Focus = CFrame.new(target)
	camera.FieldOfView = fov
	fx.dof.FocusDistance = ((focus or target) - pos).Magnitude
	fx.dof.InFocusRadius = if i == 9 then 1.65 else 5
	fx.dof.FarIntensity = if i == 9 then 0.65 else 0.18
end
return { cuts = cuts, shot = shot, film = film }
