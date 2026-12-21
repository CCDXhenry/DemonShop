-- 基础框架离线边界：信号、服务与业务替身；正式资料、保存和管理器照常执行
local R=require('@lune/roblox')
local Mock=require('./Mock')
local B={Enum=R.Enum,db=Mock.NewStore(),processingStarts=0,processingAdds=0,processingRemoves=0,clientStarts=0,uiStarts=0,soundStarts=0,notices={},clock=100,binds=0}
function B.Signal()
 local s={listeners={}}
 function s:Connect(callback)
  local c={Connected=true};function c:Disconnect() self.Connected=false end
  table.insert(self.listeners,{callback=callback,connection=c});return c
 end
 function s:Fire(...) for _,v in table.clone(self.listeners) do if v.connection.Connected then v.callback(...) end end end
 function s:Count() local n=0;for _,v in self.listeners do if v.connection.Connected then n+=1 end end;return n end
 return s
end
B.request=B.Signal();B.notify=B.Signal()
B.Net={ConnectRequest=function(cb) return B.request:Connect(cb) end,ConnectNotify=function(cb) return B.notify:Connect(cb) end,
 FireNotify=function(player,notice) table.insert(B.notices,{player=player,notice=notice});B.notify:Fire(notice) end,
 RequestPlayerInfoInit=function() B.request:Fire(B.player,{action='RequestPlayerInfoInit'}) end}
for _,name in {'SetBGMVolume','SetSoundEffectVolume','SetVibrationsOnOffState','PlayerInfoInit'} do
 B.Net['ConnectRequest'..name]=function(callback)
  return B.request:Connect(function(player,request)
   if request.action==name or (name=='PlayerInfoInit' and request.action=='RequestPlayerInfoInit') then callback(player,request.value) end
  end)
 end
end
B.Net.FireRequestPlayerInfoInit=B.Net.RequestPlayerInfoInit
B.Net.FireNotifyPlayerInfoInit=function(player,info,others,config)
 table.insert(B.notices,{player=player,notice={kind='PlayerInfoInit',localInfo=info,otherPlayers=others,playerConfigInfo=config}})
 B.notify:Fire('PlayerInfoInit',info,others,config)
end
B.Net.FireNotifyPlayersOtherPlayerInfoInit=function(id,info) B.otherNotices=(B.otherNotices or 0)+1;B.notify:Fire('OtherPlayerInfoInit',id,info) end
B.Net.FireNotifyPlayerAcquiredGamePass=function(player,id) B.notify:Fire('GamePassAcquired',id) end
B.Net.FireNotifyPlayerLeft=function(id) B.notify:Fire('PlayerLeft',id) end
B.Net.ConnectRequestUpdatePermanentLoadout=function(cb)
 return B.request:Connect(function(player,request) if request.action=='UpdatePermanentLoadout' then cb(player,request.key,request.value) end end)
end
B.Net.ConnectRequestPrepareGiftPurchase=function(cb)
 return B.request:Connect(function(player,request) if request.action=='PrepareGiftPurchase' then cb(player,request.targetUserId,request.itemId) end end)
end
B.Net.FireNotifyGiftPurchaseReady=function(player,productId,targetUserId,itemId)
 B.notify:Fire('GiftPurchaseReady',productId,targetUserId,itemId)
end
B.Net.FireNotifyPermanentDataUpdated=function(player,permanentData,noticeTextId,noticeArgs)
 B.notify:Fire('PermanentDataUpdated',permanentData,noticeTextId,noticeArgs)
end
B.Net.ConnectRequestPurchasePermanentUpgrade=function(cb)
 return B.request:Connect(function(player,request) if request.action=='PurchasePermanentUpgrade' then cb(player,request.upgradeKey,request.expectedLevel,request.requestId) end end)
end
B.Net.ConnectRequestDebugAddDiamonds=function(cb)
 return B.request:Connect(function(player,request) if request.action=='DebugAddDiamonds' then cb(player,request.amount) end end)
end
B.Net.FireNotifyDiamondDataUpdated=function(player,diamondData,resultPayload)
 B.notify:Fire('DiamondDataUpdated',diamondData,resultPayload)
end
for name,kind in {NotifyPlayerInfoInit='PlayerInfoInit',NotifyPlayersOtherPlayerInfoInit='OtherPlayerInfoInit',NotifyPlayerAcquiredGamePass='GamePassAcquired',NotifyPlayerLeft='PlayerLeft',NotifyGiftPurchaseReady='GiftPurchaseReady',NotifyPermanentDataUpdated='PermanentDataUpdated',NotifyDiamondDataUpdated='DiamondDataUpdated'} do
 B.Net['Connect'..name]=function(callback)
  return B.notify:Connect(function(received,...) if received==kind then callback(...) end end)
 end
end
B.Net.ConnectRequestReturnToLobby=function(cb) return B.request:Connect(function(p,r) if r.action=='RequestReturnToLobby' then cb(p) end end) end
B.Net.FireRequestReturnToLobby=function() B.request:Fire(B.player,{action='RequestReturnToLobby'}) end
B.workspace={attributes={},SetAttribute=function(self,k,v) self.attributes[k]=v end,GetAttribute=function(self,k) return self.attributes[k] end,GetAttributeChangedSignal=function() return B.Signal() end}
B.Context={Get=function()return 'unknown',{} end,ResolveConfig=function()return {} end}
B.mockPlayers={}
B.Players={PlayerAdded=B.Signal(),PlayerRemoving=B.Signal(),GetPlayers=function() return {} end,GetPlayerByUserId=function(_,id) if B.mockPlayers[id] then return B.mockPlayers[id] end if B.player and B.player.UserId==id then return B.player end return nil end}
B.RunService={Heartbeat=B.Signal(),Stepped=B.Signal(),IsStudio=function() return true end}
B.giftInboxDb=Mock.NewStore()
B.giftInboxStore={
 GetAsync=function(_,key)
  if B.giftInboxDb.fail then error('storageFailure') end
  return B.giftInboxDb.values[key]
 end,
 UpdateAsync=function(_,key,transform)
  if B.giftInboxDb.fail then error('storageFailure') end
  local ok=Mock.DataStoreTool.SafeUpdate(B.giftInboxDb,key,function(current) return transform(current) end)
  if not ok then error('storageFailure') end
  return B.giftInboxDb.values[key]
 end,
}
B.giftPendingMap={
 data={},
 failSet=false,
 failGet=false,
 SetAsync=function(self,key,value)
  if self.failSet then error('memoryStoreFail') end
  self.data[key]=value
 end,
 GetAsync=function(self,key)
  if self.failGet then error('memoryStoreFail') end
  return self.data[key]
 end,
 RemoveAsync=function(self,key)
  self.data[key]=nil
 end,
}
B.MemoryStoreService={GetSortedMap=function() return B.giftPendingMap end}
B.DataStoreService={GetDataStore=function(_,name)
 if name=='PermanentGiftInbox_v1' then return B.giftInboxStore end
 return B.db
end}
B.game={BindToClose=function() B.binds+=1 end}
B.Processing={new=function() return {
 Init=function() B.processingStarts+=1 end,AddPlayer=function() B.processingAdds+=1 end,
 RemovePlayer=function() B.processingRemoves+=1 end,StartMatchClock=function() end,
 SetReturnToLobbyHandler=function() end,PrepareReturnToLobby=function() end,OnPlayerReturningToLobby=function() end,
 Destroy=function() end,
} end}
B.ClientToolbar={new=function() return {Init=function() end,Destroy=function() end} end}
B.ClientProcessing={new=function() return {gui={},ui={IsHorrorSuppressed=function() return false end},Init=function() B.clientStarts+=1 end,Destroy=function() end} end}
B.UI={CreateGameScreenGui=function() B.uiStarts+=1;return {FindFirstChild=function() return nil end} end,RegisterWindow=function() end,OpenWindow=function() end,FitMarkedRoot=function() end,Destroy=function() end}
B.Sound={Init=function() B.soundStarts+=1 end,PlayBGM=function() end,SetBGMVolume=function(v) B.bgm=v end,
 SetSoundEffectVolume=function(v) B.sfx=v end,SetVibrationsOnOffState=function(v) B.vibration=v end,Destroy=function() end}
B.MarketplaceService={PromptGamePassPurchaseFinished=B.Signal(),UserOwnsGamePassAsync=function() return false end,PromptProductPurchase=function() end}
B.Analytics={Init=function() end,Destroy=function() end,AddPlayerEnterGameEvent=function() end,AddPlayerLeaveGameEvent=function() end,AddPassPurchaseEvent=function() end,AddProductPurchaseEvent=function() end}
B.Chat={new=function() return {Init=function() end,Destroy=function() end} end}
B.PermanentLoadout={new=function() return {Init=function() end,AddPlayer=function() end,RemovePlayer=function() end,Destroy=function() end} end}
B.serverInit=B.Signal()
B.ServerMsg={FirePlayerInfoInit=function(player) B.serverInit:Fire(player) end,FirePlayerPermanentDataChanged=function() end,ConnectPlayerPermanentDataChanged=function() return {Connected=true,Disconnect=function() end} end,FirePlayerDiamondDataChanged=function() end,ConnectPlayerDiamondDataChanged=function() return {Connected=true,Disconnect=function() end} end}
B.ClientMsg={FireOtherPlayerInfoInit=function(id) B.lastOther=id end,FireLocalPlayerInfoInit=function() end,FireLocalPermanentDataChanged=function() end,ConnectLocalPermanentDataChanged=function() return {Connected=true,Disconnect=function() end} end,FireLocalDiamondDataChanged=function() end,ConnectLocalDiamondDataChanged=function() return {Connected=true,Disconnect=function() end} end,FireLocalPlayerAcquiredGamePass=function() B.grants=(B.grants or 0)+1 end}
function B.Player(id)
 local p={UserId=id,Name='Player'..tostring(id),DisplayName='Player'..tostring(id),Parent=true,attributes={}}
 function p:SetAttribute(key,value) self.attributes[key]=value end
 function p:GetAttribute(key) return self.attributes[key] end
 function p:Kick(message) self.kicked=message;self.Parent=nil end
 function p:IsA(name) return name=='Player' end
 return p
end
B.Analytics.Flush=function()return true end
B.Analytics.Close=function()return true end
B.StarterGui={SetCoreGuiEnabled=function(_,kind,enabled) B.backpackCalls=(B.backpackCalls or 0)+1;B.backpackEnabled=enabled;B.backpackKind=kind end}
B.Analytics.AddPlayer=B.Analytics.AddPlayerEnterGameEvent
B.Analytics.RemovePlayer=B.Analytics.AddPlayerLeaveGameEvent
B.Players.LocalPlayer=B.Player(1001)
B.player=B.Players.LocalPlayer
return B
