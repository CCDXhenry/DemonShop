-- 本地气泡按序号消费一次，低频筛选和回收，同一事件不补播
--!strict
local Shared = script.Parent.Parent.Shared
local Rules = require(Shared.StreetRules)
local Types = require(Shared.GameTypes)
local Texts = require(Shared.GameTexts)
local Text = require(script.Parent.ProcessingTextTool)
local Fit = require(script.Parent.UIManager.TextFitting)
local Sound = require(Shared.GameSoundTool)
local npc = require(Shared.GameConfig).Npc
local cfg = npc.Speech
local player = game:GetService("Players").LocalPlayer
local Bubble = {}
type Entry = {
	id: string,
	key: string,
	rank: number,
	expires: number,
	head: BasePart,
	point: Vector3,
	distance: number,
	gui: BillboardGui?,
	sound: Sound?,
}
export type State =
	{ nextAt: number, seq: { [string]: number }, active: { [string]: Entry }, pool: { BillboardGui }, text: Text.Controller }

function Bubble.new(): State
	return { nextAt = 0, seq = {}, active = {}, pool = {}, text = Text.new() }
end

local function drop(state: State, id: string)
	local e = state.active[id]
	if not e then
		return
	end
	local gui = e.gui
	if gui then
		state.text:Clear(gui:FindFirstChild("Line") :: TextLabel)
		gui.Enabled = false
		(gui :: any).Adornee = nil
		if #state.pool < cfg.MaxActiveBubbles then
			table.insert(state.pool, gui)
		else
			gui:Destroy()
		end
	end
	if e.sound then
		Sound.Stop(e.sound)
	end
	state.active[id] = nil
end

function Bubble.Remove(state: State, id: string)
	drop(state, id)
	state.seq[id] = nil
end

function Bubble.Step(state: State, items: { [string]: Types.ItemView }, now: number)
	for id, e in state.active do
		local item = items[id]
		if
			not item
			or item.location ~= "Street"
			or item.hits >= npc.Street.StunHits
			or item.model:GetAttribute("TunnelProtected")
			or not e.head.Parent
		then
			drop(state, id)
		end
	end
	local camera = workspace.CurrentCamera
	if not camera or now < state.nextAt then
		return
	end
	state.nextAt = now + 0.1
	for id in state.active do
		if not items[id] then
			Bubble.Remove(state, id)
		end
	end
	local list: { Entry } = {}
	local voices = 0
	for id, item in items do
		local model = item.model
		local head = model:FindFirstChild("Head")
		local token = tostring(model:GetAttribute("SpeechEvent") or "")
		local seq, stamp, key = token:match("^(%d+)|([%d.]+)|(%a+)$")
		local n = tonumber(seq) or 0
		local old = state.seq[id]
		state.seq[id] = math.max(old or 0, n)
		if
			item.kind ~= "Body"
			or item.location ~= "Street"
			or item.hits >= npc.Street.StunHits
			or model:GetAttribute("TunnelProtected")
			or not head
			or not head:IsA("BasePart")
			or not head:IsDescendantOf(workspace)
		then
			drop(state, id)
			continue
		end
		if old and n > old and key and tonumber(stamp) and Texts.GetEntry(("NpcBubble" .. key) :: Texts.TextId) then
			local rank = if key:find("^Hit") or key == "Limp" then 3 elseif key:find("^Witness") then 2 else 1
			local start = tonumber(stamp) :: number
			local expires = start + (if rank == 1 then cfg.AmbientSeconds else cfg.EventSeconds)
			local prior = state.active[id]
			if Rules.Fresh(old, n, start, now, expires - start) and (not prior or prior.rank <= rank) then
				drop(state, id)
				state.active[id] =
					{ id = id, key = key, rank = rank, expires = expires, head = head, point = Vector3.zero, distance = 0 }
			end
		end
		local e = state.active[id]
		if not e then
			continue
		end
		local point, visible = camera:WorldToViewportPoint(head.Position + Vector3.yAxis * 2.1)
		e.distance = (head.Position - camera.CFrame.Position).Magnitude
		e.point = point
		if
			e.head ~= head
			or not visible
			or now >= e.expires
			or e.distance >= (if e.rank == 1 then cfg.AmbientRange else cfg.EventRange)
		then
			drop(state, id)
			continue
		end
		if e.sound and e.sound.IsPlaying then
			voices += 1
		end
		table.insert(list, e)
	end
	table.sort(list, function(a: Entry, b: Entry)
		return if a.rank == b.rank then a.distance < b.distance else a.rank > b.rank
	end)
	local shown: { Vector3 } = {}
	local ambient = 0
	local template = game.ReplicatedStorage.UI:FindFirstChild("NpcSpeechBubble")
	for _, e in list do
		local overlap = false
		for _, p in shown do
			if math.abs(p.X - e.point.X) < 182 and math.abs(p.Y - e.point.Y) < 42 then
				overlap = true
				break
			end
		end
		if
			overlap
			or #shown >= cfg.MaxActiveBubbles
			or (e.rank == 1 and ambient >= cfg.MaxAmbientBubbles)
			or not template
			or not template:IsA("BillboardGui")
		then
			drop(state, e.id)
			continue
		end
		table.insert(shown, e.point)
		if e.rank == 1 then
			ambient += 1
		end
		local gui = e.gui or table.remove(state.pool) or template:Clone()
		local label = gui:FindFirstChild("Line") :: TextLabel
		if not e.gui then
			e.gui = gui
			gui.Adornee = e.head
			gui.Parent = player:FindFirstChildOfClass("PlayerGui")
			gui.Enabled = true
			state.text:Bind(label, { textId = ("NpcBubble" .. e.key) :: Texts.TextId })
			Fit.FitTextLabel(label)
			if voices < 2 and e.distance <= 25 and (e.rank == 3 or e.key == "Inspect") then
				e.sound = Sound.Play(if e.rank == 3 then "PlayerHurt" else "UIClick", e.head.Position, 0.25)
				voices += 1
			end
		end
		local range = if e.rank == 1 then cfg.AmbientRange else cfg.EventRange
		local fade = math.clamp((e.distance - cfg.FadeStart) / (range - cfg.FadeStart), 0, 1)
		label.TextTransparency = fade
		label.BackgroundTransparency = 0.12 + 0.88 * fade
	end
end

function Bubble.Destroy(state: State)
	for id in state.active do
		drop(state, id)
	end
	for _, gui in state.pool do
		gui:Destroy()
	end
	state.text:Destroy()
end
return Bubble
