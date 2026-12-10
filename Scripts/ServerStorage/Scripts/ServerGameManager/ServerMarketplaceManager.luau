-- 商城基础管理器：校验配置通行证、同服赠礼挂单与 ProcessReceipt 幂等发奖及装备库更新
--!strict
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local Shared = game:GetService("ReplicatedStorage").Scripts.Shared
local Config = require(Shared.GameConfig)
local Lifecycle = require(Shared.LifecycleTool)
local Net = require(Shared.NetMsg)
local ProfileRules = require(Shared.PlayerProfileRules)
local SaveRules = require(Shared.SaveRules)
local Info = require(script.Parent.Parent.ServerGameInfo)
local Analytics = require(script.Parent.Parent.AnalyticsTool)

local Manager = {}
Manager.__index = Manager
export type ReceiptInfo = { PlayerId: number, ProductId: number, PurchaseId: string, CurrencySpent: number?, PlaceIdWherePurchased: number?, CurrencyType: Enum.CurrencyType? }

type PendingGift = {
	targetUserId: number,
	itemId: number,
	productId: number,
	createdAt: number,
}

export type Manager = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	receiptCallback: ((ReceiptInfo) -> Enum.ProductPurchaseDecision)?,
	pendingGifts: { [number]: PendingGift },
	lastLoadoutAt: { [Player]: number },
}, Manager))

local activeInstance: Manager? = nil

local function Configured(id: number): boolean
	if id <= 0 then
		return false
	end
	for _, configured in Config.GamePassId do
		if configured == id then
			return true
		end
	end
	return false
end

local function ProcessProductReceipt(self: Manager, receipt: ReceiptInfo): Enum.ProductPurchaseDecision
	local buyer = Players:GetPlayerByUserId(receipt.PlayerId)
	if not buyer or not Info.IsActive(buyer) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if Info.HasProcessedReceipt(buyer, receipt.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local itemId = ProfileRules.GetItemIdByProductId(receipt.ProductId)
	if not itemId then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local pending = self.pendingGifts[buyer.UserId]
	if pending and pending.productId == receipt.ProductId and pending.itemId == itemId and pending.targetUserId ~= buyer.UserId then
		if os.clock() - pending.createdAt > Config.PermanentTuning.GiftSessionExpireSeconds then
			self.pendingGifts[buyer.UserId] = nil
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local target = Players:GetPlayerByUserId(pending.targetUserId)
		if not target or not Info.IsActive(target) or Info.HasPermanentItem(target, itemId) then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local cfg = Config.PermanentItems[itemId]
		local granted = Info.GrantPermanentItem(
			target,
			itemId,
			"Gift",
			"PermShopGiftNoticeReceived",
			{ buyer.DisplayName, if cfg then cfg.name_t else tostring(itemId) }
		)
		if not granted then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		Info.RecordProcessedReceipt(buyer, receipt.PurchaseId)
		self.pendingGifts[buyer.UserId] = nil
		local buyerInfo = Info.GetPlayerInfo(buyer)
		if buyerInfo then
			Net.FireNotifyPermanentDataUpdated(
				buyer,
				SaveRules.CopyPermanentData(buyerInfo.permanentData),
				"PermShopGiftNoticeSent",
				{ target.DisplayName }
			)
		end
		Analytics.AddProductPurchaseEvent(buyer, receipt :: any)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	-- 自购分支（包含显式自购挂单或跨服重放收据时的直发自己，已拥有则拒绝吞单）
	if pending and pending.targetUserId == buyer.UserId then
		self.pendingGifts[buyer.UserId] = nil
	end
	if Info.HasPermanentItem(buyer, itemId) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local granted = Info.GrantPermanentItem(buyer, itemId, "Purchase")
	if not granted then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	Info.RecordProcessedReceipt(buyer, receipt.PurchaseId)
	Analytics.AddProductPurchaseEvent(buyer, receipt :: any)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function Manager.ProcessReceipt(receipt: ReceiptInfo): Enum.ProductPurchaseDecision
	local instance = activeInstance
	if not instance then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return ProcessProductReceipt(instance, receipt)
end

function Manager.new(): Manager
	return setmetatable({
		scope = nil,
		receiptCallback = nil,
		pendingGifts = {},
		lastLoadoutAt = {},
	}, Manager)
end

function Manager.CheckOwnedGamePasses(self: Manager, player: Player): ()
	local scope = self.scope
	if not scope then
		return
	end
	scope:Spawn(function(): ()
		for _, id in Config.GamePassId do
			if id <= 0 then
				continue
			end
			if not scope.alive or not Info.IsActive(player) then
				return
			end
			local ok, owned = pcall(function(): boolean
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id)
			end)
			if ok and owned and scope.alive and Info.IsActive(player) then
				Info.SetPlayerGamePassAcquired(player, id)
			end
		end
	end)
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	self.pendingGifts[player.UserId] = nil
	self.lastLoadoutAt[player] = nil
end

function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	activeInstance = self
	scope:Connect(MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Instance, id: number, purchased: boolean): ()
		if purchased and player:IsA("Player") and Configured(id) and Info.SetPlayerGamePassAcquired(player, id) then
			Analytics.AddPassPurchaseEvent(player, id, Config.GamePassPrice[id] or 0)
		end
	end))
	scope:Connect(Net.ConnectRequestUpdatePermanentLoadout(function(player: Player, key: string, value: string | boolean): ()
		if not Info.IsActive(player) then
			return
		end
		local now = os.clock()
		local lastAt = self.lastLoadoutAt[player] or 0
		if now - lastAt < Config.PermanentTuning.LoadoutUpdateInterval then
			return
		end
		self.lastLoadoutAt[player] = now
		Info.UpdatePermanentLoadout(player, key, value)
	end))
	scope:Connect(Net.ConnectRequestPrepareGiftPurchase(function(player: Player, targetUserId: number, itemId: number): ()
		if not Info.IsActive(player) then
			return
		end
		local cfg = Config.PermanentItems[itemId]
		if not cfg then
			return
		end
		local productId = cfg.productId
		if productId <= 0 then
			local buyerInfo = Info.GetPlayerInfo(player)
			if buyerInfo then
				Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(buyerInfo.permanentData), "PermShopGiftUnavailable")
			end
			return
		end
		if targetUserId == player.UserId then
			if Info.HasPermanentItem(player, itemId) then
				return
			end
			self.pendingGifts[player.UserId] = {
				targetUserId = player.UserId,
				itemId = itemId,
				productId = productId,
				createdAt = os.clock(),
			}
			Net.FireNotifyGiftPurchaseReady(player, productId, player.UserId, itemId)
			return
		end
		local target = Players:GetPlayerByUserId(targetUserId)
		if not target or not Info.IsActive(target) or Info.HasPermanentItem(target, itemId) then
			return
		end
		self.pendingGifts[player.UserId] = {
			targetUserId = targetUserId,
			itemId = itemId,
			productId = productId,
			createdAt = os.clock(),
		}
		Net.FireNotifyGiftPurchaseReady(player, productId, targetUserId, itemId)
	end))
	-- Roblox 的 ProcessReceipt 是只写回调，不能读取；该入口为本项目唯一安装点。
	local callback = Manager.ProcessReceipt
	self.receiptCallback = callback
	MarketplaceService.ProcessReceipt = callback
end

function Manager.Destroy(self: Manager): ()
	if activeInstance == self then
		activeInstance = nil
	end
	table.clear(self.pendingGifts)
	table.clear(self.lastLoadoutAt)
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	MarketplaceService.ProcessReceipt = Manager.ProcessReceipt
	self.receiptCallback = nil
end

export type ServerMarketplaceManager = Manager
return Manager