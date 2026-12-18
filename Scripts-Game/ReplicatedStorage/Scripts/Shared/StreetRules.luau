-- 街道个体状态的纯判定，供服务端与离线回归共用
--!strict
local Rules = {}

function Rules.Injury(hp: number, maximum: number, threshold: number): "Down" | "Limping" | "Hurt" | "Healthy"
	if hp <= 0 then
		return "Down"
	end
	if hp >= maximum then
		return "Healthy"
	end
	return if hp / maximum <= threshold then "Limping" else "Hurt"
end

function Rules.Surprised(action: string?, hp: number): boolean
	return hp > 0 and (action == "Sit" or action == "Lean" or action == "Inspect" or action == "Chat")
end

function Rules.Owns(owner: string?, id: string, lease: number?, generation: number?): boolean
	return owner == id and lease ~= nil and lease == generation
end

function Rules.Night(phase: string?): boolean
	return phase == "Night" or phase == "DawnBlocked"
end

function Rules.Available(
	phase: string?,
	protected: boolean?,
	stagger: number?,
	flee: number?,
	panic: number?,
	now: number
): boolean
	return phase == "Strolling" and not protected and math.max(stagger or 0, flee or 0, panic or 0) <= now
end

function Rules.Incident(
	distance: number,
	radius: number,
	near: number,
	outer: number,
	down: boolean,
	visible: boolean,
	budget: number
): string
	if distance <= near then
		return "Panic"
	end
	if distance <= radius then
		return if down and visible and budget > 0 then "Witness" else "Panic"
	end
	return if distance <= outer and visible then "Observe" else "None"
end

function Rules.Mark(seen: { [string]: number }, id: string, epoch: number): boolean
	if seen[id] == epoch then
		return false
	end
	seen[id] = epoch
	return true
end

function Rules.Reciprocal(id: string, partnerBack: string?): boolean
	return partnerBack == id
end

function Rules.PairWalk(enabled: boolean, night: boolean, distance: number, protected: boolean, clear: boolean): boolean
	return enabled and not night and distance <= 8 and not protected and clear
end

function Rules.Fresh(previous: number?, seq: number, start: number, now: number, duration: number): boolean
	return previous ~= nil and seq > previous and start <= now + 0.15 and start + duration > now
end

return Rules
