-- 大厅 3D 永久道具展台控制器：陈列预览模型、旋转悬浮动画、价格/拥有状态标牌与靠近按 E 弹窗
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TranslationTool = require(ReplicatedStorage.Core.Scripts.Client.TranslationTool)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local Lifecycle = require(Shared.LifecycleTool)

local Client = script.Parent.Parent
local ClientGameInfo = require(Client.ClientGameInfo)
local ClientMsg = require(Client.ClientMsg)
local UIManager = require(Client.UIManager)

local Controller = {}
Controller.__index = Controller

type StandView = {
	itemId: number,
	model: Model,
	anchorCF: CFrame,
	spinSpeed: number,
	bobAmplitude: number,
	showcaseModel: Model?,
	priceLabel: TextLabel?,
	phaseOffset: number,
}

export type Controller = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	stands: { StandView },
	elapsed: number,
}, Controller))

local function FindPreviewTemplate(modelName: string): Model?
	local models = ReplicatedStorage:FindFirstChild("Models")
	if not models then
		return nil
	end
	for _, folderName in { "Previews", "Effects" } do
		local folder = models:FindFirstChild(folderName)
		local node = if folder then folder:FindFirstChild(modelName) else nil
		if node and node:IsA("Model") then
			return node
		end
	end
	return nil
end

local function RefreshBillboards(self: Controller): ()
	for _, stand in self.stands do
		local lbl = stand.priceLabel
		local cfg = Config.PermanentItems[stand.itemId]
		if lbl and cfg then
			if ClientGameInfo.HasPermanentItem(stand.itemId) then
				TranslationTool.CustomAutoLocalizeTextLabel(lbl, GameTexts.PermanentShop.PermShopOwnedTag.source)
				lbl.TextColor3 = Color3.fromRGB(105, 240, 155)
			else
				TranslationTool.CustomAutoLocalizeTextLabel(
					lbl,
					GameTexts.PermanentShop.PermShopPriceTag.source,
					GameTexts.PermanentShop.PermShopPriceTag.key,
					{ tostring(cfg.priceRobux) }
				)
				lbl.TextColor3 = cfg.accentColor
			end
		end
	end
end

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
		stands = {},
		elapsed = 0,
	}, Controller)
end

function Controller.Init(self: Controller): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	self.elapsed = 0

	local folder = workspace:FindFirstChild("PermanentDisplayStands")
	if folder then
		for idx, child in folder:GetChildren() do
			if child:IsA("Model") then
				local itemId = child:GetAttribute("PermanentItemId")
				local anchor = child:FindFirstChild("ShowcaseAnchor")
				if type(itemId) == "number" and itemId >= 1 and math.floor(itemId) == itemId and Config.PermanentItems[itemId] and anchor and anchor:IsA("BasePart") then
					local cfg = Config.PermanentItems[itemId]
					local tpl = FindPreviewTemplate(cfg.previewModel)
					local showcase: Model? = nil
					if tpl then
						local clone = tpl:Clone()
						clone.Name = "ShowcasePreview_" .. tostring(itemId)
						clone.Archivable = false
						for _, desc in clone:GetDescendants() do
							if desc:IsA("BasePart") then
								desc.Anchored = true
								desc.CanCollide = false
								desc.CanTouch = false
								desc.CanQuery = false
							elseif desc:IsA("ParticleEmitter") then
								if desc.Name == "GoldSparkle" then
									desc.Enabled = true
								elseif desc.Name == "SaleBurstEmitter" or desc.Name == "TurboFlameEmitter" then
									desc.Enabled = false
								end
							end
						end
						clone:PivotTo(anchor.CFrame)
						clone.Parent = child
						scope:Own(clone)
						showcase = clone
					end

					local promptAnchor = child:FindFirstChild("PromptAnchor")
					local prompt = if promptAnchor then promptAnchor:FindFirstChildWhichIsA("ProximityPrompt") else nil
					if prompt then
						scope:Connect(prompt.Triggered:Connect(function(): ()
							UIManager.CloseWindow(Config.WindowId.PermanentShop)
							UIManager.OpenWindow(Config.WindowId.PermanentShop, { focusItemId = itemId })
						end))
					end

					local bb = child:FindFirstChild("InfoBillboard")
					local priceLbl = if bb then bb:FindFirstChild("PriceText", true) else nil
					local rawSpin = child:GetAttribute("SpinSpeed")
					local rawBob = child:GetAttribute("BobAmplitude")

					table.insert(self.stands, {
						itemId = itemId,
						model = child,
						anchorCF = anchor.CFrame,
						spinSpeed = if type(rawSpin) == "number" then rawSpin else 42,
						bobAmplitude = if type(rawBob) == "number" then rawBob else 0.22,
						showcaseModel = showcase,
						priceLabel = if priceLbl and priceLbl:IsA("TextLabel") then priceLbl else nil,
						phaseOffset = idx * 1.1,
					})
				end
			end
		end
	end

	scope:Connect(ClientMsg.ConnectLocalPermanentDataChanged(function(): ()
		RefreshBillboards(self)
	end))
	scope:Connect(RunService.RenderStepped:Connect(function(dt: number): ()
		self.elapsed += dt
		for _, stand in self.stands do
			if stand.showcaseModel then
				local bob = math.sin(self.elapsed * 2.2 + stand.phaseOffset) * stand.bobAmplitude
				local yaw = math.rad(self.elapsed * stand.spinSpeed)
				stand.showcaseModel:PivotTo(stand.anchorCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, yaw, 0))
			end
		end
	end))

	RefreshBillboards(self)
end

function Controller.Destroy(self: Controller): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	table.clear(self.stands)
end

return Controller