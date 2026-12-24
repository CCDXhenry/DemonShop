-- 商城基础管理器：校验配置通行证、独立赠礼挂单持久化、离线收件箱与 ProcessReceipt 落盘幂等发奖
--!strict
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local DataStoreService = game:GetService("DataStoreService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local MarketplaceTool = require(ServerStorage.Core.Scripts.MarketplaceTool)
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
	targetDisplayName: string,
	itemId: number,
	productId: number,
	createdAt: number,
}

type GiftInboxEntry = {
	receiptId: string,
	itemId: number,
	buyerUserId: number,
	buyerDisplayName: string,
	createdAt: number,
}

export type Manager = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
	receiptCallback: ((ReceiptInfo) -> Enum.ProductPurchaseDecision)?,
	pendingGifts: { [string]: PendingGift },
	pendingGiftMap: any?,
	giftInboxStore: any?,
	lastLoadoutAt: { [Player]: number },
}, Manager))

local activeInstance: Manager? = nil

local function GiftPendingKey(buyerUserId: number, giftProductId: number): string
	return "gift:" .. tostring(buyerUserId) .. ":" .. tostring(giftProductId)
end

local function GetPendingGiftMap(self: Manager): any?
	if self.pendingGiftMap ~= nil then
		return self.pendingGiftMap
	end
	local ok, map = pcall(function(): any
		return MemoryStoreService:GetSortedMap(Config.PermanentTuning.GiftPendingStoreName)
	end)
	if ok and map ~= nil then
		self.pendingGiftMap = map
		return map
	end
	return nil
end

local function GetGiftInboxStore(self: Manager): any?
	if self.giftInboxStore ~= nil then
		return self.giftInboxStore
	end
	local ok, ds = pcall(function(): any
		return DataStoreService:GetDataStore(Config.PermanentTuning.GiftInboxDataStoreName)
	end)
	if ok and ds ~= nil then
		self.giftInboxStore = ds
		return ds
	end
	return nil
end

local function SavePendingGift(self: Manager, key: string, payload: PendingGift): boolean
	local map = GetPendingGiftMap(self)
	if not map then
		return RunService:IsStudio()
	end
	local ok, err = pcall(function(): any
		map:SetAsync(key, payload, Config.PermanentTuning.GiftPendingTtlSeconds)
		return nil
	end)
	if not ok then
		warn("[ServerMarketplaceManager] MemoryStore SetAsync failed:", err)
		return RunService:IsStudio()
	end
	return true
end

local function LoadPendingGift(self: Manager, key: string): PendingGift?
	local cached = self.pendingGifts[key]
	if cached then
		if os.time() - cached.createdAt <= Config.PermanentTuning.GiftPendingTtlSeconds then
			return cached
		end
		self.pendingGifts[key] = nil
	end
	local map = GetPendingGiftMap(self)
	if not map then
		return nil
	end
	local ok, remote = pcall(function(): any
		return map:GetAsync(key)
	end)
	if not ok or typeof(remote) ~= "table" then
		return nil
	end
	local record = remote :: { [string]: unknown }
	if
		typeof(record.targetUserId) ~= "number"
		or typeof(record.itemId) ~= "number"
		or typeof(record.productId) ~= "number"
		or typeof(record.createdAt) ~= "number"
	then
		return nil
	end
	local parsed: PendingGift = {
		targetUserId = record.targetUserId,
		targetDisplayName = if typeof(record.targetDisplayName) == "string" then record.targetDisplayName else tostring(record.targetUserId),
		itemId = record.itemId,
		productId = record.productId,
		createdAt = record.createdAt,
	}
	self.pendingGifts[key] = parsed
	return parsed
end

local function ClearPendingGift(self: Manager, key: string): ()
	self.pendingGifts[key] = nil
	local map = GetPendingGiftMap(self)
	if not map then
		return
	end
	task.spawn(function(): ()
		pcall(function(): ()
			map:RemoveAsync(key)
		end)
	end)
end

local function EnqueueGiftInbox(self: Manager, targetUserId: number, entry: GiftInboxEntry): boolean
	local store = GetGiftInboxStore(self)
	if not store then
		return false
	end
	local alreadyQueued = false
	local inboxFull = false
	local ok, err = pcall(function(): any
		return store:UpdateAsync(tostring(targetUserId), function(current: unknown): unknown
			local list: { GiftInboxEntry } = {}
			if typeof(current) == "table" then
				for _, item in current :: { unknown } do
					if typeof(item) == "table" then
						local row = item :: { [string]: unknown }
						if row.receiptId == entry.receiptId then
							alreadyQueued = true
							return nil
						end
						table.insert(list, item :: GiftInboxEntry)
					end
				end
			end
			if #list >= Config.PermanentTuning.GiftInboxMaxEntries then
				inboxFull = true
				return nil
			end
			table.insert(list, entry)
			return list
		end)
	end)
	if alreadyQueued then
		return true
	end
	if inboxFull or not ok then
		if not ok then
			warn("[ServerMarketplaceManager] GiftInbox UpdateAsync failed:", err)
		end
		return false
	end
	return true
end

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

local function ProcessSelfPurchase(self: Manager, buyer: Player, receipt: ReceiptInfo, itemId: number): Enum.ProductPurchaseDecision
	if Info.HasPermanentItem(buyer, itemId) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local snapshot = Info.SnapshotPermanentData(buyer)
	if not Info.GrantPermanentItemSilent(buyer, itemId, "Purchase") then
		if snapshot then
			Info.RestorePermanentData(buyer, snapshot)
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not Info.RecordProcessedReceipt(buyer, receipt.PurchaseId) then
		if snapshot then
			Info.RestorePermanentData(buyer, snapshot)
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local saved, saveReason = Info.Save(buyer)
	if not saved then
		warn("[ServerMarketplaceManager] Buyer save failed on purchase:", buyer.UserId, saveReason)
		if snapshot then
			Info.RestorePermanentData(buyer, snapshot)
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	Info.NotifyPermanentDataCommitted(buyer, itemId)
	Analytics.AddProductPurchaseEvent(buyer, receipt :: any)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function ProcessGiftPurchase(self: Manager, buyer: Player, receipt: ReceiptInfo, itemId: number): Enum.ProductPurchaseDecision
	local key = GiftPendingKey(buyer.UserId, receipt.ProductId)
	local pending = LoadPendingGift(self, key)
	if
		not pending
		or pending.productId ~= receipt.ProductId
		or pending.itemId ~= itemId
		or pending.targetUserId == buyer.UserId
	then
		-- 赠礼独立 ProductId 找不到有效挂单时严禁回退自购，返回 NotProcessedYet 交由平台退款
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if os.time() - pending.createdAt > Config.PermanentTuning.GiftPendingTtlSeconds then
		ClearPendingGift(self, key)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local cfg = Config.PermanentItems[itemId]
	local itemLabel = if cfg then cfg.name_t else tostring(itemId)
	local target = Players:GetPlayerByUserId(pending.targetUserId)
	local targetLabel = pending.targetDisplayName

	if target and target.Parent and Info.IsActive(target) then
		targetLabel = target.DisplayName
		if not Info.HasProcessedReceipt(target, receipt.PurchaseId) then
			if Info.HasPermanentItem(target, itemId) then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			local targetSnapshot = Info.SnapshotPermanentData(target)
			if not Info.GrantPermanentItemSilent(target, itemId, "Gift") then
				if targetSnapshot then
					Info.RestorePermanentData(target, targetSnapshot)
				end
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			if not Info.RecordProcessedReceipt(target, receipt.PurchaseId) then
				if targetSnapshot then
					Info.RestorePermanentData(target, targetSnapshot)
				end
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			local targetSaved, targetReason = Info.Save(target)
			if not targetSaved then
				warn("[ServerMarketplaceManager] Target save failed on gift:", target.UserId, targetReason)
				if targetSnapshot then
					Info.RestorePermanentData(target, targetSnapshot)
				end
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			Info.NotifyPermanentDataCommitted(target, itemId, "PermShopGiftNoticeReceived", { buyer.DisplayName, itemLabel })
		end
	else
		local queued = EnqueueGiftInbox(self, pending.targetUserId, {
			receiptId = receipt.PurchaseId,
			itemId = itemId,
			buyerUserId = buyer.UserId,
			buyerDisplayName = buyer.DisplayName,
			createdAt = os.time(),
		})
		if not queued then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
	end

	local buyerSnapshot = Info.SnapshotPermanentData(buyer)
	if not Info.RecordProcessedReceipt(buyer, receipt.PurchaseId) then
		if buyerSnapshot then
			Info.RestorePermanentData(buyer, buyerSnapshot)
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local buyerSaved, buyerReason = Info.Save(buyer)
	if not buyerSaved then
		warn("[ServerMarketplaceManager] Buyer save failed on gift receipt:", buyer.UserId, buyerReason)
		if buyerSnapshot then
			Info.RestorePermanentData(buyer, buyerSnapshot)
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	ClearPendingGift(self, key)
	local buyerInfo = Info.GetPlayerInfo(buyer)
	if buyerInfo then
		Net.FireNotifyPermanentDataUpdated(
			buyer,
			SaveRules.CopyPermanentData(buyerInfo.permanentData),
			"PermShopGiftNoticeSent",
			{ targetLabel }
		)
	end
	Analytics.AddProductPurchaseEvent(buyer, receipt :: any)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function ProcessProductReceipt(self: Manager, receipt: ReceiptInfo): Enum.ProductPurchaseDecision
	local buyer = Players:GetPlayerByUserId(receipt.PlayerId)
	if not buyer or not Info.IsActive(buyer) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if Info.HasProcessedReceipt(buyer, receipt.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local itemId, purchaseMode = ProfileRules.ResolveProductPurchase(receipt.ProductId)
	if not itemId or not purchaseMode then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if purchaseMode == "Gift" then
		return ProcessGiftPurchase(self, buyer, receipt, itemId)
	end
	return ProcessSelfPurchase(self, buyer, receipt, itemId)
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
		pendingGiftMap = nil,
		giftInboxStore = nil,
		lastLoadoutAt = {},
	}, Manager)
end

function Manager.ClaimPendingGiftInbox(self: Manager, player: Player): ()
	if not player.Parent or not Info.IsActive(player) then
		return
	end
	local store = GetGiftInboxStore(self)
	if not store then
		return
	end
	local ok, raw = pcall(function(): any
		return store:GetAsync(tostring(player.UserId))
	end)
	if not ok or typeof(raw) ~= "table" then
		return
	end
	local entries = raw :: { unknown }
	if #entries == 0 then
		return
	end

	local consumedIds: { [string]: boolean } = {}
	for _, rawEntry in entries do
		if not player.Parent or not Info.IsActive(player) then
			break
		end
		if typeof(rawEntry) ~= "table" then
			continue
		end
		local entry = rawEntry :: { [string]: unknown }
		local receiptId = entry.receiptId
		local itemId = entry.itemId
		local buyerName = entry.buyerDisplayName
		if typeof(receiptId) ~= "string" or receiptId == "" or typeof(itemId) ~= "number" or not Config.PermanentItems[itemId] then
			continue
		end
		if Info.HasProcessedReceipt(player, receiptId) then
			consumedIds[receiptId] = true
			continue
		end
		local snapshot = Info.SnapshotPermanentData(player)
		local granted = false
		if not Info.HasPermanentItem(player, itemId) then
			granted = Info.GrantPermanentItemSilent(player, itemId, "Gift")
		end
		if not Info.RecordProcessedReceipt(player, receiptId) then
			if snapshot then
				Info.RestorePermanentData(player, snapshot)
			end
			continue
		end
		local saved, saveReason = Info.Save(player)
		if not saved then
			warn("[ServerMarketplaceManager] Claim gift inbox save failed:", player.UserId, saveReason)
			if snapshot then
				Info.RestorePermanentData(player, snapshot)
			end
			continue
		end
		consumedIds[receiptId] = true
		if granted then
			local cfg = Config.PermanentItems[itemId]
			local senderLabel = if typeof(buyerName) == "string" and buyerName ~= "" then buyerName else "Friend"
			Info.NotifyPermanentDataCommitted(
				player,
				itemId,
				"PermShopGiftNoticeReceived",
				{ senderLabel, if cfg then cfg.name_t else tostring(itemId) }
			)
		end
	end

	if next(consumedIds) == nil then
		return
	end
	pcall(function(): any
		return store:UpdateAsync(tostring(player.UserId), function(current: unknown): unknown
			if typeof(current) ~= "table" then
				return nil
			end
			local remaining: { unknown } = {}
			local changed = false
			for _, item in current :: { unknown } do
				if typeof(item) == "table" then
					local row = item :: { [string]: unknown }
					local rid = row.receiptId
					if typeof(rid) == "string" and consumedIds[rid] then
						changed = true
						continue
					end
				end
				table.insert(remaining, item)
			end
			if not changed then
				return nil
			end
			return remaining
		end)
	end)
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
			local ok, owned = MarketplaceTool.SafeUserOwnsGamePass(player, id)
			if ok and owned == true and scope.alive and Info.IsActive(player) then
				Info.SetPlayerGamePassAcquired(player, id)
			end
		end
	end)
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	local prefix = "gift:" .. tostring(player.UserId) .. ":"
	for key in self.pendingGifts do
		if string.sub(key, 1, #prefix) == prefix then
			self.pendingGifts[key] = nil
		end
	end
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
		if not cfg or not cfg.showInShop then
			local buyerInfo = Info.GetPlayerInfo(player)
			if buyerInfo then
				Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(buyerInfo.permanentData), "PermShopGiftUnavailable")
			end
			return
		end
		if targetUserId == player.UserId then
			local productId = cfg.productId
			if productId <= 0 then
				local buyerInfo = Info.GetPlayerInfo(player)
				if buyerInfo then
					Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(buyerInfo.permanentData), "PermShopGiftUnavailable")
				end
				return
			end
			if Info.HasPermanentItem(player, itemId) then
				return
			end
			Net.FireNotifyGiftPurchaseReady(player, productId, player.UserId, itemId)
			return
		end

		local giftProductId = cfg.giftProductId
		if giftProductId <= 0 then
			local buyerInfo = Info.GetPlayerInfo(player)
			if buyerInfo then
				Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(buyerInfo.permanentData), "PermShopGiftUnavailable")
			end
			return
		end
		local target = Players:GetPlayerByUserId(targetUserId)
		if not target or not Info.IsActive(target) or Info.HasPermanentItem(target, itemId) then
			return
		end
		local payload: PendingGift = {
			targetUserId = targetUserId,
			targetDisplayName = target.DisplayName,
			itemId = itemId,
			productId = giftProductId,
			createdAt = os.time(),
		}
		local key = GiftPendingKey(player.UserId, giftProductId)
		if not SavePendingGift(self, key, payload) then
			local buyerInfo = Info.GetPlayerInfo(player)
			if buyerInfo then
				Net.FireNotifyPermanentDataUpdated(player, SaveRules.CopyPermanentData(buyerInfo.permanentData), "PermShopGiftUnavailable")
			end
			return
		end
		self.pendingGifts[key] = payload
		Net.FireNotifyGiftPurchaseReady(player, giftProductId, targetUserId, itemId)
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