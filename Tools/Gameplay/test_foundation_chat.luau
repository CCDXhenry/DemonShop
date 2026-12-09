-- 执行正式清档命令：验证原生默认存档、配置入口与权限隔离
local C=require('./ChatBoundary')
local Chat=require('./ServerPlayerChatCommandManager')
local QuickCommand=require('./QuickCommandService')
local checks=0
local function check(v,label)assert(v,label);checks+=1 end
local disabled=Chat.new();C.Config.ClearDataStorePlaceId=0;disabled:Init()
check(C.command:Count()==0,'unconfigured reset target registers no command')
check(C.addCoinsCommand:Count()==1,'non-production add-coins command registers without reset place')
disabled:Destroy()
check(C.addCoinsCommand:Count()==0,'destroy disconnects add-coins command')
C.Config.ClearDataStorePlaceId=123
local manager=Chat.new();manager:Init();manager:Init()
check(C.command:Count()==1 and C.addCoinsCommand:Count()==1,'configured commands register once')
C.gm=false;C.command:Fire({UserId=C.player.UserId})
check(#C.calls==0,'non GM cannot reset')
C.gm=true;C.studio=true;C.command:Fire({UserId=C.player.UserId})
check(#C.calls==0,'Studio cannot reset')
C.studio=false;C.command:Fire({UserId=-999})
check(#C.calls==0,'unresolved player cannot reset')
C.command:Fire({UserId=C.player.UserId})
check(#C.calls==1 and C.calls[1].place==123 and C.calls[1].data.gameStartPlaceId==456,'teleport uses configured reset and entry places')
local saved=C.calls[1].data.defaultPlayerSaveInfo
check(saved.dataVersion==0 and saved.version==nil and saved.coins==0 and saved.loginDays==1,'reset payload carries native foundation save')
check(C.options[1].destroyed,'successful teleport releases options')
C.fail=true;C.command:Fire({UserId=C.player.UserId})
check(C.options[2].destroyed,'failed teleport also releases options')
manager:Destroy();check(C.command:Count()==0 and C.addCoinsCommand:Count()==0,'command lifecycle disconnects')

-- AddCoins 命令校验：仅限非正式环境 + GM 玩家，支持默认与指定正整数数量
do
	C.Config.GameId = 999
	C.game.GameId = 999
	C.studio = false
	local prodManager = Chat.new()
	prodManager:Init()
	check(C.addCoinsCommand:Count() == 0, 'production environment does not register AddCoinsCommand')
	prodManager:Destroy()

	-- 非正式云端环境 (GameId ~= Config.GameId)
	C.game.GameId = 888
	C.studio = false
	local stagingManager = Chat.new()
	stagingManager:Init()
	check(C.addCoinsCommand:Count() == 1, 'non-production cloud registers AddCoinsCommand')
	table.clear(C.addedCoins)
	C.gm = false
	C.addCoinsCommand:Fire({ UserId = C.player.UserId }, '/AddCoins 500')
	check(#C.addedCoins == 0, 'non-GM cannot add coins')
	C.addCoinsCommand:Fire({ UserId = -1 }, '/AddCoins 800')
	check(#C.addedCoins == 0, 'non-production cloud rejects negative studio test user ids')
	C.gm = true
	C.addCoinsCommand:Fire({ UserId = -999 }, '/AddCoins 500')
	check(#C.addedCoins == 0, 'unresolved player cannot add coins')
	C.addCoinsCommand:Fire({ UserId = C.player.UserId }, '/AddCoins 300')
	check(#C.addedCoins == 1 and C.addedCoins[1].player == C.player and C.addedCoins[1].amount == 300, 'GM can add explicit coins in non-production cloud')
	-- 运行期间切到正式环境也必须拒绝触发
	C.game.GameId = 999
	C.addCoinsCommand:Fire({ UserId = C.player.UserId }, '/AddCoins 300')
	check(#C.addedCoins == 1, 'production trigger guard rejects AddCoinsCommand')
	stagingManager:Destroy()

	-- Studio 环境即使 GameId 等于正式 GameId 也允许测试
	C.studio = true
	C.game.GameId = 999
	local studioManager = Chat.new()
	studioManager:Init()
	check(C.addCoinsCommand:Count() == 1, 'Studio registers AddCoinsCommand')
	table.clear(C.addedCoins)
	C.addCoinsCommand:Fire({ UserId = C.player.UserId }, '/AddCoins')
	check(#C.addedCoins == 1 and C.addedCoins[1].amount == 1000, 'AddCoins defaults to 1000 when no amount argument provided')
	C.addCoinsCommand:Fire({ UserId = C.player.UserId }, '/AddCoins 2500')
	check(#C.addedCoins == 2 and C.addedCoins[2].amount == 2500, 'AddCoins parses positive integer argument')
	for _, invalid in { '/AddCoins -5', '/AddCoins 0', '/AddCoins 1.5', '/AddCoins abc' } do
		C.addCoinsCommand:Fire({ UserId = C.player.UserId }, invalid)
	end
	check(#C.addedCoins == 2, 'AddCoins rejects non-positive, fractional, and non-numeric arguments')
	C.gm = false
	C.addCoinsCommand:Fire({ UserId = C.player.UserId }, '/AddCoins 100')
	check(#C.addedCoins == 2, 'Studio positive non-GM user cannot add coins')
	C.addCoinsCommand:Fire({ UserId = -1 }, '/AddCoins 800')
	check(#C.addedCoins == 3 and C.addedCoins[3].player == C.playersById[-1] and C.addedCoins[3].amount == 800, 'Studio local test client -1 can add explicit coins')
	C.addCoinsCommand:Fire({ UserId = -2 }, '/AddCoins')
	check(#C.addedCoins == 4 and C.addedCoins[4].player == C.playersById[-2] and C.addedCoins[4].amount == 1000, 'Studio local test client -2 defaults to 1000')
	studioManager:Destroy()
	check(C.addCoinsCommand:Count() == 0, 'AddCoinsCommand disconnects on Destroy')
end

do
	local player = C.playersById[-1]
	local chat, quick = Chat.new(), QuickCommand.new()
	C.studio = true
	chat:Init()
	quick:Init()
	local function lastNotice()
		return C.quickCommandNotices[#C.quickCommandNotices].notice
	end
	quick:AddPlayer(player)
	check(lastNotice().enabled == true and lastNotice().healthLocked == false, 'permission includes initial lock state')
	C.lockHealthCommand:Fire({UserId=player.UserId}, '/lockhp on')
	check(QuickCommand.IsHealthLocked(player) and lastNotice().healthLocked == true, 'chat enables lock and updates the panel')
	C.quickCommandRequest:Fire(player, {command='lockhp',args={'on'}})
	check(lastNotice().ok and QuickCommand.IsHealthLocked(player), 'explicit repeated on is idempotent')
	C.quickCommandRequest:Fire(player, {rawText='lockhp off extra'})
	check(not lastNotice().ok and lastNotice().healthLocked == true, 'invalid arguments keep the confirmed state')
	C.quickCommandRequest:Fire(player, {rawText='/LOCKHP OFF'})
	check(lastNotice().ok and lastNotice().healthLocked == false, 'typed panel command can switch off')
	C.quickCommandRequest:Fire(C.player, {command='lockhp',args={'on'}})
	check(not lastNotice().ok and not QuickCommand.IsHealthLocked(C.player), 'non-GM request cannot enable lock')
	local carries = 0
	QuickCommand.RegisterHandler('carrybody', function(target, args)
		check(target == player and #args == 0, 'carry command targets the invoker with no arguments')
		carries += 1
		return true, 'carried'
	end)
	C.quickCommandRequest:Fire(player, {command='carrybody',args={}})
	C.quickCommandRequest:Fire(player, {rawText='/CARRYBODY'})
	check(lastNotice().ok and carries == 2, 'button and typed carry command route one request each')
	C.quickCommandRequest:Fire(C.player, {command='carrybody',args={}})
	check(not lastNotice().ok and carries == 2, 'non-GM request cannot give a carried body')
	QuickCommand.UnregisterHandler('carrybody')
	C.quickCommandRequest:Fire(player, {command='lockhp',args={'on'}})
	C.playerRemoving:Fire(player)
	check(not QuickCommand.IsHealthLocked(player), 'leaving clears lock')
	C.studio = false
	C.gm = true
	C.game.GameId = C.Config.GameId
	C.lockHealthCommand:Fire({UserId=C.player.UserId}, '/lockhp on')
	C.quickCommandRequest:Fire(C.player, {command='lockhp',args={'on'}})
	check(not lastNotice().ok and not QuickCommand.IsHealthLocked(C.player), 'production rejects both entry points')
	C.Config.GameId = 0
	C.game.PlaceId = C.Config.GamePlaceId + 1
	C.quickCommandRequest:Fire(C.player, {command='lockhp',args={'on'}})
	check(not lastNotice().ok and not QuickCommand.IsHealthLocked(C.player), 'unconfigured production ID blocks unknown cloud places')
	C.game.PlaceId = C.Config.GamePlaceId
	C.quickCommandRequest:Fire(C.player, {command='lockhp',args={'on'}})
	check(lastNotice().ok and QuickCommand.IsHealthLocked(C.player), 'configured development place supports GM even before a production ID is assigned')
	quick:Destroy()
	chat:Destroy()
end

do
	local applyHit = require('./ProtectedPlayerHit')
	local humanoid = { Health = 100, shielded = false }
	function humanoid:TakeDamage(damage)
		if not self.shielded then self.Health -= damage end
	end
	check(applyHit(humanoid, false, 20) == 20 and humanoid.Health == 80, 'non-lethal damage applies normally')
	check(applyHit(humanoid, false, 200) == 79 and humanoid.Health == 1, 'ordinary fatal damage stops at 1 HP')
	check(applyHit(humanoid, true, 500) == 0 and humanoid.Health == 1, 'repeated instant kills at the floor leave health unchanged')
	humanoid.Health = 0.5
	check(applyHit(humanoid, true, 500) == 0 and humanoid.Health == 0.5, 'protection never heals sub-1 HP')
	humanoid.Health = 100
	humanoid.shielded = true
	check(applyHit(humanoid, false, 20) == 0 and humanoid.Health == 100, 'ordinary attacks still respect a ForceField')
	check(applyHit(humanoid, true, 500) == 99 and humanoid.Health == 1, 'instant kill is reduced to 1 HP')
end

print(string.format('PASS: %d foundation chat and quick-command assertions',checks))
