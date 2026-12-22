-- 夜间首遇演出共用服务器时间，迟到的客户端读取同一份状态。
--!strict
local Film = {}
local seen: { [string]: boolean } = {}
local deadline = 0
local current = ""
local protectionEnd = 0

function Film.Begin(kind: string): ()
	if seen[kind] or Film.Active() then
		return
	end
	seen[kind] = true
	current = kind
	local started = workspace:GetServerTimeNow()
	deadline = started + 10
	workspace:SetAttribute("NightFilmStart", started)
	protectionEnd = deadline + 1
	workspace:SetAttribute("NightFilmEnd", deadline)
	workspace:SetAttribute("NightFilmKind", kind)
end

function Film.Active(): boolean
	return deadline > 0 and workspace:GetServerTimeNow() < deadline
end

-- 保护独立于护符复活计时，避免互相覆盖或留下玩家属性。
function Film.Protected(): boolean
	return protectionEnd > workspace:GetServerTimeNow()
end

function Film.Stop(reset: boolean): ()
	if reset or Film.Active() then
		protectionEnd = 0
	end
	if reset then
		table.clear(seen)
	end
	deadline = 0
	current = ""
	workspace:SetAttribute("NightFilmKind", nil)
	workspace:SetAttribute("NightFilmEnd", nil)
	workspace:SetAttribute("NightFilmStart", nil)
end

function Film.Step(validFog: boolean, validSeal: boolean, validEgg: boolean): boolean
	if deadline == 0 then
		return false
	end
	if
		not Film.Active()
		or not ((current == "Fog" and validFog) or (current == "Seal" and validSeal) or (current == "Egg" and validEgg))
	then
		Film.Stop(false)
		return false
	end
	return true
end
return Film
