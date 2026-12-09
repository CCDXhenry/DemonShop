-- 大厅组队与开局等待离线规则回归测试
local Config = require('./GameConfig')
local Rules = require('./LobbyTeamRules')

local checks = 0
local function check(cond: boolean, label: string)
	assert(cond, label)
	checks += 1
end

-- 1. 区域索引与人数上限校验
check(Rules.IsValidTeamAreaIndex(1) and Rules.IsValidTeamAreaIndex(4), "area 1..4 must be valid")
check(not Rules.IsValidTeamAreaIndex(0) and not Rules.IsValidTeamAreaIndex(5) and not Rules.IsValidTeamAreaIndex(1.5), "out-of-range or float area index rejected")
check(Rules.ClampPlayerCountLimit(1) == 1 and Rules.ClampPlayerCountLimit(4) == 4, "valid player count limits 1..4")
check(Rules.ClampPlayerCountLimit(0) == nil and Rules.ClampPlayerCountLimit(5) == nil and Rules.ClampPlayerCountLimit(2.5) == nil, "invalid player count limits rejected")

-- 2. 区域进入判定与三色灯语义基础
check(Rules.IsTeamAreaEnterable(Config.LobbyTeamAreaState.WaitingToCreateTeam, 0, 4, false), "empty area is enterable")
check(not Rules.IsTeamAreaEnterable(Config.LobbyTeamAreaState.CreatingTeam, 0, 4, false), "creating area blocks others")
check(Rules.IsTeamAreaEnterable(Config.LobbyTeamAreaState.CreatingTeam, 0, 4, true), "creating area remains enterable for creator")
check(Rules.IsTeamAreaEnterable(Config.LobbyTeamAreaState.WaitingToStart, 2, 4, false), "waiting non-full area is enterable")
check(not Rules.IsTeamAreaEnterable(Config.LobbyTeamAreaState.WaitingToStart, 4, 4, false), "full area blocks join")

-- 3. 满员与仅好友入队拦截
local ok1, reason1 = Rules.CanJoinWaitingTeam(4, 4, false, true)
check(not ok1 and reason1 == Config.TeamJoinFailedReason.TeamFull, "full team returns TeamFull reason")

local ok2, reason2 = Rules.CanJoinWaitingTeam(2, 4, true, false)
check(not ok2 and reason2 == Config.TeamJoinFailedReason.NotFriend, "friends-only rejects non-friend with NotFriend")

local ok3, reason3 = Rules.CanJoinWaitingTeam(2, 4, true, true)
check(ok3 and reason3 == nil, "friends-only allows friend")

-- 4. 满员自动缩短倒计时至 FullCountdownTime (5s)
check(Rules.ComputeShortenedCountdown(20, 4, 4) == Config.LobbyTeam.FullCountdownTime, "full team shortens 20s to 5s")
check(Rules.ComputeShortenedCountdown(3, 4, 4) == 3, "shortened countdown never increases remaining time")
check(Rules.ComputeShortenedCountdown(20, 3, 4) == 20, "non-full team keeps 20s countdown")

-- 5. 游戏服开局等待门槛：全员到齐或超时
check(not Rules.ShouldStartMatch(0, 0, 1, 0, 20), "zero players never starts")
check(not Rules.ShouldStartMatch(1, 1, 2, 5, 20), "1/2 players before timeout keeps waiting")
check(not Rules.ShouldStartMatch(2, 1, 2, 5, 20), "2/2 online but only 1 GameReady keeps waiting")
check(Rules.ShouldStartMatch(2, 2, 2, 5, 20), "2/2 online and 2 GameReady starts immediately")
check(Rules.ShouldStartMatch(1, 1, 3, 20, 20), "timeout unlocks match even if teammates failed to arrive")

-- 6. SceneType 与 PlaceId 场景识别
local prevLobby = Config.LobbyPlaceId
local prevGame = Config.GamePlaceId
Config.LobbyPlaceId = 110812537538556
Config.GamePlaceId = 91202462830255
check(Config.GetCurrentSceneType(Config.LobbyPlaceId) == Config.SceneType.Lobby, "LobbyPlaceId resolves to SceneType.Lobby")
check(Config.GetCurrentSceneType(Config.GamePlaceId) == Config.SceneType.Game, "GamePlaceId resolves to SceneType.Game")
check(Config.GetCurrentSceneType(0) == Config.SceneType.Unknown and Config.GetCurrentSceneType(999999999) == Config.SceneType.Unknown, "unknown or zero placeId resolves to SceneType.Unknown")
Config.LobbyPlaceId = prevLobby
Config.GamePlaceId = prevGame

print(string.format("PASS: %d lobby team & match-start rule assertions", checks))
