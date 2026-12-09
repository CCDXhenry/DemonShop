-- 客户端自动化表现控制器：同步解锁底盘状态/文本、自动化机器运行态与打手头顶铭牌
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local GameData = require(Shared:WaitForChild("GameData"))
local Types = require(Shared:WaitForChild("GameTypes"))
local AutomationRules = require(Shared.AutomationRules)
local Lifecycle = require(Shared:WaitForChild("LifecycleTool"))
local ProcessingText = require(script.Parent.Parent.ProcessingTextTool)

export type Host = {
	padsFolder: Instance?,
	autoRuneMachine: Instance?,
	autoSmelterMachine: Instance?,
	getPadTexts: () -> ProcessingText.Controller,
	getPadTextsBound: () -> { [Model]: boolean },
	getScope: () -> Lifecycle.Lifecycle,
	getCoins: () -> number,
}

local ClientAutomationController = {}
local player = Players.LocalPlayer

function ClientAutomationController.SyncMachineWorking(
	host: Host,
	snapshot: Types.Snapshot?,
	serverNow: number
): ()
	local autoRuneMachine = host.autoRuneMachine
	if autoRuneMachine then
		local working = snapshot ~= nil and (snapshot.autoRuneEnds or 0) > serverNow
		if autoRuneMachine:GetAttribute("Working") ~= working then
			autoRuneMachine:SetAttribute("Working", working)
		end
	end
	local autoSmelterMachine = host.autoSmelterMachine
	if autoSmelterMachine then
		local working = snapshot ~= nil and (snapshot.autoSmelterEnds or 0) > serverNow
		if autoSmelterMachine:GetAttribute("Working") ~= working then
			autoSmelterMachine:SetAttribute("Working", working)
		end
	end
end

function ClientAutomationController.UpdateAutomationViews(host: Host, snapshot: Types.Snapshot?): ()
	local coins = host.getCoins()
	local unlocked = if snapshot then snapshot.unlockedFacilities else nil
	local padsFolder = host.padsFolder
	local padTexts = host.getPadTexts()
	local padTextsBound = host.getPadTextsBound()
	if padsFolder then
		for _, child in padsFolder:GetChildren() do
			if child:IsA("Model") then
				AutomationRules.SyncPad(child, unlocked, coins)
				if not padTextsBound[child] then
					local facilityId = child:GetAttribute("FacilityId")
					if typeof(facilityId) == "number" and facilityId >= 1 and facilityId % 1 == 0 then
						local guiAnchor = child:FindFirstChild("GuiAnchor")
						local bb = if guiAnchor then guiAnchor:FindFirstChild("PadGui") else nil
						if bb and bb:IsA("BillboardGui") then
							bb.AutoLocalize = false
						end
						local card = if bb then bb:FindFirstChild("CardFrame") else nil
						if card then
							local titleLabel = card:FindFirstChild("TitleText")
							local titleSource = AutomationRules.DescribeTitle(facilityId)
							if titleLabel and titleLabel:IsA("TextLabel") and titleSource then
								padTexts:BindSource(titleLabel, titleSource)
							end
							local descLabel = card:FindFirstChild("DescText")
							local descSource = AutomationRules.DescribeDesc(facilityId)
							if descLabel and descLabel:IsA("TextLabel") and descSource then
								padTexts:BindSource(descLabel, descSource)
							end
							local priceFrame = card:FindFirstChild("PriceFrame")
							local priceLabel = if priceFrame then priceFrame:FindFirstChild("PriceText") else nil
							local priceDesc = AutomationRules.DescribePrice(facilityId)
							if priceLabel and priceLabel:IsA("TextLabel") and priceDesc then
								padTexts:Bind(priceLabel, priceDesc)
							end
							padTextsBound[child] = true
						end
					end
				end
			end
		end
	end
	ClientAutomationController.SyncMachineWorking(host, snapshot, workspace:GetServerTimeNow())
end

function ClientAutomationController.BindBruteNameplates(host: Host): ()
	local playerGui = player:WaitForChild("PlayerGui")
	local ui = ReplicatedStorage:WaitForChild("UI")
	local scope = host.getScope()
	local padTexts = host.getPadTexts()
	local bindings: { [BasePart]: { gui: BillboardGui, label: TextLabel } } = {}
	local function OnAdded(instance: Instance): ()
		if instance.Name ~= "Head" or not instance:IsA("BasePart") or bindings[instance] then
			return
		end
		local agent = instance.Parent
		if not agent or not agent:IsA("Model") or agent:GetAttribute("AgentRole") ~= "Brute" then
			return
		end
		local agentId = agent:GetAttribute("AgentId")
		local facilityId: number? = if agentId == "HellBrute_1"
			then GameData.FacilityId.Brute1
			elseif agentId == "HellBrute_2" then GameData.FacilityId.Brute2
			else nil
		local facility = if facilityId then GameData.GetFacility(facilityId) else nil
		if not facility then
			return
		end
		local template = ui:FindFirstChild("BruteNameGui")
		if not template or not template:IsA("BillboardGui") then
			return
		end
		local nameplate = template:Clone()
		local contentFrame = nameplate:FindFirstChild("ContentFrame")
		local nameText = if contentFrame then contentFrame:FindFirstChild("NameText") else nil
		if not nameText or not nameText:IsA("TextLabel") then
			nameplate:Destroy()
			return
		end
		nameplate.Adornee = instance
		nameplate.Parent = playerGui
		bindings[instance] = { gui = nameplate, label = nameText }
		scope:Own(nameplate)
		padTexts:BindSource(nameText, facility.name_t)
	end
	local function OnRemoving(instance: Instance): ()
		if not instance:IsA("BasePart") then
			return
		end
		local binding = bindings[instance]
		if binding then
			bindings[instance] = nil
			padTexts:Clear(binding.label)
			binding.gui:Destroy()
		end
	end
	scope:Connect(workspace.DescendantAdded:Connect(OnAdded))
	scope:Connect(workspace.DescendantRemoving:Connect(OnRemoving))
	local runtime = workspace:FindFirstChild("GameRuntime")
	local agents = runtime and runtime:FindFirstChild("AutomationAgents")
	if agents then
		for _, instance in agents:GetDescendants() do
			OnAdded(instance)
		end
	end
end

return ClientAutomationController
