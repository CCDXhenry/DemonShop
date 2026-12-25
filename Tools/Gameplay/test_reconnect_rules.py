"""Run offline Lune unit tests for reconnect rules and SaveRules compatibility (Lobby Scripts/)."""
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".cache" / "reconnect-rules"
OUT.mkdir(parents=True, exist_ok=True)
(OUT / "GameConfig").mkdir(parents=True, exist_ok=True)

shared = ROOT / "Scripts" / "ReplicatedStorage" / "Scripts" / "Shared"
(OUT / "FoundationDateBoundary.luau").write_text(
    (ROOT / "Tools" / "Gameplay" / "FoundationDateBoundary.luau").read_text(encoding="utf-8"),
    encoding="utf-8",
)

for data_name in (
    "WeaponData",
    "CarryToolData",
    "BruteWeaponData",
    "BruteCarryToolData",
    "PersonalAbilityData",
    "AutomationFacilityData",
    "PermanentItemData",
    "BulletPassiveData",
    "PermanentUpgradeData",
    "SettlementDiamondData",
    "WhiteBodyData",
    "HorrorDayData",
):
    src = shared / "GameConfig" / f"{data_name}.luau"
    if src.exists():
        (OUT / "GameConfig" / f"{data_name}.luau").write_text(src.read_text(encoding="utf-8"), encoding="utf-8")

gc_text = (shared / "GameConfig" / "init.luau").read_text(encoding="utf-8")
start = gc_text.index("local replicatedStorage:")
end = gc_text.index("--游戏版本")
gc_text = (
    gc_text[:start]
    + "local D=require('./FoundationDateBoundary')\nlocal DateTimeExtension,DateTime=D.DateTimeExtension,D.DateTime\n"
    + gc_text[end:]
)
for data_name in ("PermanentItemData", "PermanentUpgradeData", "SettlementDiamondData", "HorrorDayData"):
    gc_text = gc_text.replace(f"require(script.{data_name})", f"require('./GameConfig/{data_name}')")
gc_text = (
    "local Color3=require('@lune/roblox').Color3\n"
    "local Vector3=require('@lune/roblox').Vector3\n"
    "local game={GameId=0,PlaceId=0}\n"
    + gc_text
)
(OUT / "GameConfig.luau").write_text(gc_text, encoding="utf-8")

for name in ("ReconnectRules", "SaveRules"):
    text = (shared / f"{name}.luau").read_text(encoding="utf-8")
    text = text.replace("require(script.Parent.GameConfig)", "require('./GameConfig')")
    text = text.replace("require(script.Parent.ReconnectRules)", "require('./ReconnectRules')")
    (OUT / f"{name}.luau").write_text(text, encoding="utf-8")

test_script = r"""
local Config = require("./GameConfig")
local ReconnectRules = require("./ReconnectRules")
local SaveRules = require("./SaveRules")

local function expect(cond, msg)
	if not cond then
		error("ASSERTION FAILED: " .. msg, 2)
	end
end

-- 1. TTL 过期边界与长局 3600s vs 关服 600s
local now = 1_700_000_000
expect(not ReconnectRules.IsExpired(now + 1, now), "future timestamp should not expire")
expect(ReconnectRules.IsExpired(now, now), "equal timestamp should expire")
expect(ReconnectRules.IsExpired(now - 1, now), "past timestamp should expire")
expect(ReconnectRules.IsExpired(0/0, now), "NaN should expire")
expect(not ReconnectRules.IsExpired(now + Config.Reconnect.ActiveRoomTtlSeconds, now + 900), "active 1h TTL survives 15min match")
expect(ReconnectRules.IsExpired(now + Config.Reconnect.ClosingRoomTtlSeconds, now + 600), "closing 10min TTL expires at 600s")

-- 2. DawnBlocked 与 rem <= 0 重建回退判定
local p1, r1 = ReconnectRules.ResolveRebuildClock("Day", 123.7)
expect(p1 == "Day" and r1 == 123, "Day remaining floors to 123")
local p2, r2 = ReconnectRules.ResolveRebuildClock("Night", 45.2)
expect(p2 == "Night" and r2 == 45, "Night remaining floors to 45")
local p3, r3 = ReconnectRules.ResolveRebuildClock("DawnBlocked", 0)
expect(p3 == "Night" and r3 == Config.Reconnect.DawnBlockedRebuildBufferSeconds, "DawnBlocked falls back to Night buffer")
local p4, r4 = ReconnectRules.ResolveRebuildClock("Day", 0)
expect(p4 == "Night" and r4 == Config.Reconnect.DawnBlockedRebuildBufferSeconds, "zero remaining falls back to Night buffer")
local p5, r5 = ReconnectRules.ResolveRebuildClock("Night", -5)
expect(p5 == "Night" and r5 == Config.Reconnect.DawnBlockedRebuildBufferSeconds, "negative remaining falls back to Night buffer")

-- 3. 紧凑品质数组校验
expect(ReconnectRules.ValidateQualityCounts({0, 0, 0}), "zero triple valid")
expect(ReconnectRules.ValidateQualityCounts({2, 5, 1}), "positive triple valid")
expect(not ReconnectRules.ValidateQualityCounts({1, 2}), "length 2 invalid")
expect(not ReconnectRules.ValidateQualityCounts({1, 2, 3, 4}), "length 4 invalid")
expect(not ReconnectRules.ValidateQualityCounts({-1, 0, 0}), "negative invalid")
expect(not ReconnectRules.ValidateQualityCounts({1.5, 0, 0}), "float invalid")
expect(not ReconnectRules.ValidateQualityCounts({Config.Reconnect.MaxQualityCount + 1, 0, 0}), "overflow invalid")
expect(not ReconnectRules.ValidateQualityCounts({[1] = 1, [3] = 2}), "sparse invalid")

-- 4. ReconnectSaveData 校验与防白嫖
local validSnap = {
	matchId = "11111111-1111-1111-1111-111111111111",
	roundId = "22222222-2222-2222-2222-222222222222",
	accessCode = "test-access-code-abc",
	expiresAt = now + 600,
	coins = 500,
	levels = { weapon = 2, carryTool = 1 },
	starterCoinsGranted = true,
	upgradeStarterCoinsGranted = false,
	leftDayIndex = 3,
	pendingTalismanOnLeave = false,
	potions = { 1, 2, 0 },
}
local okSnap, errSnap = ReconnectRules.ValidateReconnectSaveData(validSnap)
expect(okSnap, "valid snapshot rejected: " .. tostring(errSnap))
expect(not ReconnectRules.ShouldForcePersonalDefeatOnReconnect(validSnap), "no talisman should not force defeat")

local talismanSnap = ReconnectRules.CopyReconnectSaveData(validSnap)
talismanSnap.pendingTalismanOnLeave = true
expect(ReconnectRules.ShouldForcePersonalDefeatOnReconnect(talismanSnap), "pending talisman must force defeat")
expect(not ReconnectRules.EqualReconnectSaveData(validSnap, talismanSnap), "different talisman flag should differ")

local badDay = ReconnectRules.CopyReconnectSaveData(validSnap)
badDay.leftDayIndex = 0
expect(not ReconnectRules.ValidateReconnectSaveData(badDay), "leftDayIndex 0 invalid")

local badCoins = ReconnectRules.CopyReconnectSaveData(validSnap)
badCoins.coins = -10
expect(not ReconnectRules.ValidateReconnectSaveData(badCoins), "negative coins invalid")

local badPotions = ReconnectRules.CopyReconnectSaveData(validSnap)
badPotions.potions = { 1, 2 }
expect(not ReconnectRules.ValidateReconnectSaveData(badPotions), "short potions invalid")

-- 5. MatchReconnectRecord 校验
local validRecord = {
	d = 3,
	ph = "Night",
	rem = 120,
	f = { 1, 3 },
	b = { { 1, 2 }, { 0, 1 } },
	p = 18,
	mp = { 3, 1, 0 },
	ac = { 2, 0, 1 },
	ap = { 1, 1, 0 },
	ms = { 0, 2, 1 },
	as = { 1, 0, 0 },
	expiresAt = now + 3600,
}
local okRec, errRec = ReconnectRules.ValidateMatchRecord(validRecord)
expect(okRec, "valid match record rejected: " .. tostring(errRec))

local badRec = table.clone(validRecord)
badRec.ph = "DawnBlocked"
expect(not ReconnectRules.ValidateMatchRecord(badRec), "DawnBlocked must not be persisted directly")

-- 6. SaveRules 兼容 nil / 合法 / 非法 reconnectData
local prof = SaveRules.New(now)
expect(prof.reconnectData == nil, "default reconnectData is nil")
local vNil, errNil = SaveRules.Validate(prof)
expect(vNil, "default profile with nil reconnectData valid: " .. tostring(errNil))

prof.reconnectData = validSnap
local vWith, errWith = SaveRules.Validate(prof)
expect(vWith, "profile with valid reconnectData valid: " .. tostring(errWith))

local copied = SaveRules.Copy(prof)
expect(SaveRules.Equal(prof, copied), "copied profile equals original")
copied.reconnectData.potions[1] = 9
expect(not SaveRules.Equal(prof, copied), "mutating copied potions breaks equality")
expect(prof.reconnectData.potions[1] == 1, "copy must deep clone potions")

prof.reconnectData.matchId = ""
local vBad = SaveRules.Validate(prof)
expect(not vBad, "profile with empty matchId invalid")

-- 7. 提前离场天数与倒计时格式化
expect(ReconnectRules.ComputeSurvivedNightsForEarlyLeave(1) == 0, "day 1 -> 0 nights")
expect(ReconnectRules.ComputeSurvivedNightsForEarlyLeave(4) == 3, "day 4 -> 3 nights")
expect(ReconnectRules.ComputeSurvivedNightsForEarlyLeave(0) == 0, "day 0 -> 0 nights")
expect(ReconnectRules.FormatCountdown(600) == "10:00", "600s -> 10:00")
expect(ReconnectRules.FormatCountdown(65.1) == "1:06", "65.1s -> 1:06")
expect(ReconnectRules.FormatCountdown(0) == "0:00", "0s -> 0:00")
expect(ReconnectRules.FormatCountdown(-12) == "0:00", "-12s -> 0:00")

print("PASS: ReconnectRules & SaveRules (all assertions passed)")
"""

test_file = OUT / "test_reconnect_rules.luau"
test_file.write_text(test_script, encoding="utf-8")

res = subprocess.run(["lune", "run", str(test_file)], capture_output=True, text=True, encoding="utf-8")
sys.stdout.write(res.stdout)
sys.stderr.write(res.stderr)
sys.exit(res.returncode)
