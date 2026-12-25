-- 首次入场保护，只允许客户端单向提前解除，超时或换角色时回收。
--!strict
local Players = game:GetService("Players")
local Guard = {}
local ORIG_TRANSPARENCY_ATTR = "OpeningGuardOrigTransparency"
local AVATAR_BASE_HIDDEN_ATTR = "AvatarBaseHidden"
local active: { [Player]: () -> () } = {}
function Guard.Finish(p: Player)
	local release = active[p]
	if release then
		release()
	end
end
function Guard.Begin(p: Player)
	if p:GetAttribute("OpeningActive") ~= nil then
		return
	end
	p:SetAttribute("OpeningActive", true)
	local cons: { RBXScriptConnection } = {}
	local undo: { () -> () } = {}
	local hidden: { [Instance]: boolean } = {}
	local current: Model? = nil
	local function release()
		if active[p] ~= release then
			return
		end
		active[p] = nil
		for _, c in cons do
			c:Disconnect()
		end
		for _, f in undo do
			pcall(f)
		end
		p:SetAttribute("OpeningActive", false)
	end
	active[p] = release
	local function hide(v: Instance)
		if hidden[v] then
			return
		end
		hidden[v] = true
		if v:IsA("BasePart") then
			local alpha, collide, touch, anchor = v.Transparency, v.CanCollide, v.CanTouch, v.Anchored
			v:SetAttribute(ORIG_TRANSPARENCY_ATTR, alpha)
			v.Transparency = 1
			v.CanCollide = false
			v.CanTouch = false
			if v.Name == "HumanoidRootPart" then
				v.Anchored = true
			end
			table.insert(undo, function()
				v:SetAttribute(ORIG_TRANSPARENCY_ATTR, nil)
				if v:GetAttribute(AVATAR_BASE_HIDDEN_ATTR) ~= true then
					v.Transparency = alpha
				end
				v.CanCollide = collide
				v.CanTouch = touch
				if v.Name == "HumanoidRootPart" then
					v.Anchored = anchor
				end
			end)
		elseif v:IsA("Decal") then
			local a = v.Transparency
			v:SetAttribute(ORIG_TRANSPARENCY_ATTR, a)
			v.Transparency = 1
			table.insert(undo, function()
				v:SetAttribute(ORIG_TRANSPARENCY_ATTR, nil)
				if v:GetAttribute(AVATAR_BASE_HIDDEN_ATTR) ~= true then
					v.Transparency = a
				end
			end)
		elseif v:IsA("Humanoid") then
			local mode = v.DisplayDistanceType
			v.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			table.insert(undo, function()
				v.DisplayDistanceType = mode
			end)
		elseif v:IsA("BillboardGui") or v:IsA("ParticleEmitter") or v:IsA("Trail") then
			local obj: any = v
			local enabled = obj.Enabled
			obj.Enabled = false
			table.insert(undo, function()
				obj.Enabled = enabled
			end)
		end
	end
	local function bind(char: Model)
		if current then
			return
		end
		current = char
		local shield = Instance.new("ForceField")
		shield.Visible = false
		shield.Parent = char
		table.insert(undo, function()
			shield:Destroy()
		end)
		table.insert(cons, char.DescendantAdded:Connect(hide))
		for _, v in char:GetDescendants() do
			hide(v)
		end
	end
	task.delay(65, release)
	table.insert(cons, p.CharacterRemoving:Connect(release))
	table.insert(cons, p.CharacterAdded:Connect(bind))
	if p.Character then
		bind(p.Character)
	end
end
return Guard
