-- 大厅组队与开局等待纯规则：校验队伍人数、区域可进入性、满员倒计时缩短及开局到齐门槛
--!strict
local Config = require(script.Parent.GameConfig)

local Rules = {}

local function IsFiniteInteger(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge and value % 1 == 0
end

function Rules.IsValidTeamAreaIndex(index: unknown): boolean
	return IsFiniteInteger(index) and (index :: number) >= 1 and (index :: number) <= Config.LobbyTeam.AreaCount
end

function Rules.ClampPlayerCountLimit(limit: unknown): number?
	if not IsFiniteInteger(limit) then
		return nil
	end
	local count = limit :: number
	if count < Config.LobbyTeam.PlayerCountMin or count > Config.LobbyTeam.PlayerCountLimit then
		return nil
	end
	return count
end

function Rules.IsTeamAreaEnterable(
	state: number,
	playerCount: number,
	playerCountLimit: number,
	isCreatorLocalPlayer: boolean
): boolean
	if state == Config.LobbyTeamAreaState.WaitingToCreateTeam then
		return true
	end
	if state == Config.LobbyTeamAreaState.CreatingTeam then
		return isCreatorLocalPlayer
	end
	if state == Config.LobbyTeamAreaState.WaitingToStart then
		return playerCount < playerCountLimit
	end
	return false
end

function Rules.CanJoinWaitingTeam(
	playerCount: number,
	playerCountLimit: number,
	isFriendsOnly: boolean,
	isFriendWithLeader: boolean
): (boolean, number?)
	if playerCount >= playerCountLimit then
		return false, Config.TeamJoinFailedReason.TeamFull
	end
	if isFriendsOnly and not isFriendWithLeader then
		return false, Config.TeamJoinFailedReason.NotFriend
	end
	return true, nil
end

function Rules.ComputeShortenedCountdown(currentCountdown: number, playerCount: number, playerCountLimit: number): number
	if playerCount < playerCountLimit then
		return currentCountdown
	end
	if currentCountdown > Config.LobbyTeam.FullCountdownTime then
		return Config.LobbyTeam.FullCountdownTime
	end
	return currentCountdown
end

function Rules.ShouldStartMatch(
	onlineCount: number,
	readyCount: number,
	startPlayerCount: number,
	waitElapsed: number,
	timeout: number?
): boolean
	if onlineCount <= 0 or readyCount <= 0 then
		return false
	end
	local effectiveTimeout = if type(timeout) == "number" and timeout >= 0 then timeout else Config.MatchStart.WaitTimeout
	if waitElapsed >= effectiveTimeout then
		return true
	end
	local requiredCount = math.clamp(math.floor(startPlayerCount), 1, Config.LobbyTeam.PlayerCountLimit)
	return onlineCount >= requiredCount and readyCount >= onlineCount
end

return Rules
