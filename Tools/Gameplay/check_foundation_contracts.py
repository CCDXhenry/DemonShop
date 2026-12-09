"""Guard the read-only reference's public module contracts and dual-place project boundaries."""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
manifest = json.loads((ROOT / "Tools/Gameplay/foundation-reference.json").read_text(encoding="utf-8"))
checks = 0


def check(value, label):
    global checks
    assert value, label
    checks += 1


def local_script(place_root: Path, path: str):
    base = place_root / Path(*path.split("."))
    for candidate in (base.with_suffix(".luau"), base / "init.luau", base.with_suffix(".legacy.luau"), base.with_suffix(".local.luau")):
        if candidate.is_file():
            return candidate
    return None


def count_parameters(value):
    depth = 0
    count = 1 if value.strip() else 0
    for c in value:
        if c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
        elif c == "," and depth == 0:
            count += 1
    return count


def signature(source, method):
    match = re.search(r"function\s+\w+\." + re.escape(method) + r"\s*\(", source)
    if not match:
        return None
    depth = 1
    index = match.end()
    for end in range(index, len(source)):
        if source[end] == "(":
            depth += 1
        elif source[end] == ")":
            depth -= 1
            if not depth:
                return source[index:end]
    raise AssertionError("Unclosed function " + method)


installer = (ROOT / "Tools/Gameplay/build-foundation-assets.luau").read_text(encoding="utf-8")

for place_name, place_dir in (("Lobby", ROOT / "Scripts"), ("Game", ROOT / "Scripts-Game")):
    for row in manifest["rows"]:
        if row["class"] not in ("ModuleScript", "LocalScript", "Script"):
            continue
        file = local_script(place_dir, row["path"])
        check(file is not None, f"[{place_name}] Missing reference module {row['path']}")
        source = file.read_text(encoding="utf-8")
        check(len(source.strip()) > 40, f"[{place_name}] Empty reference module {row['path']}")
        for contract in row.get("contracts", []):
            method = contract["method"]
            actual = signature(source, method)
            check(
                actual is not None or re.search(r"\w+\." + re.escape(method) + r"\s*=", source),
                f"[{place_name}] Missing public method {row['path']}.{method}",
            )
            if actual is not None:
                check(
                    count_parameters(actual) >= count_parameters(contract["parameters"]),
                    f"[{place_name}] Removed public parameters {row['path']}.{method}",
                )

    for path, name in [
        ("ServerStorage.Scripts.ServerGameManager", "ServerGameManager"),
        ("ReplicatedStorage.Scripts.Client.ClientGameManager", "ClientGameManager"),
        ("ServerStorage.Scripts.ServerGameManager.ServerMarketplaceManager", "ServerMarketplaceManager"),
        ("ServerStorage.Scripts.ServerGameManager.ServerPlayerSettingManager", "ServerPlayerSettingManager"),
        ("ServerStorage.Scripts.ServerGameManager.ServerPlayerChatCommandManager", "ServerPlayerChatCommandManager"),
    ]:
        check("export type " + name + " =" in local_script(place_dir, path).read_text(encoding="utf-8"), f"[{place_name}] reference exported type {name}")

    shared = place_dir / "ReplicatedStorage/Scripts/Shared"
    net = (shared / "NetMsg.luau").read_text(encoding="utf-8")
    for row in manifest["rows"]:
        if row["class"] == "RemoteEvent":
            name = row["path"].split(".")[-1]
            check('"' + name + '"' in installer and '"' + name + '"' in net, f"[{place_name}] Missing reference event {name}")

    config_path = shared / "GameConfig" / "init.luau"
    if not config_path.exists():
        config_path = shared / "GameConfig.luau"
    config = config_path.read_text(encoding="utf-8")
    check("local GameConfig = {}" in config and "return GameConfig" in config, f"[{place_name}] reference configuration module shape")
    sections = [
        "GameConfig.GameVersion =",
        "GameConfig.ABTestVersion =",
        "GameConfig.PlayerSaveInfoDataVersion =",
        "GameConfig.GameId =",
        "GameConfig.GamePassId =",
        "GameConfig.GamePassPrice =",
        "export type SettingInfo =",
        "export type PlayerConfigInfo =",
        "export type PlayerSaveInfo =",
        "export type PlayerInfo = PlayerSaveInfo &",
        "export type ReceiptInfo =",
        "function GameConfig.CreateDefaultPlayerSaveInfo(",
        "export type ClientLocalPlayerSaveInfo =",
        "export type ClientOtherPlayerSaveInfo =",
    ]
    check(
        all(section in config for section in sections) and [config.index(section) for section in sections] == sorted(config.index(section) for section in sections),
        f"[{place_name}] reference configuration section order",
    )
    check("PersistentPlayerSaveInfo" not in config and "AsPlayerSaveInfo" not in config and "setmetatable" not in config, f"[{place_name}] storage adapters stay outside base configuration")
    check("FoundationNotify" not in (shared / "FoundationNet.luau").read_text(encoding="utf-8"), f"[{place_name}] Retired foundation transport accessed")

    server = place_dir / "ServerStorage/Scripts"
    info = (server / "ServerGameInfo.luau").read_text(encoding="utf-8")
    check("setmetatable" not in info and "export type PlayerInfo = Config.PlayerInfo" in info, f"[{place_name}] public native PlayerInfo has no proxy metatable")
    check("local sessions:" in info and "profile:" not in info and "record.profile" not in info, f"[{place_name}] save session bookkeeping is private and not a second profile")
    check("function Info.AcquirePlayerSaveInfo(" in info and "function Info.Load(" not in info, f"[{place_name}] acquisition is separate from native initialization")
    init = info[info.index("function Info.InitPlayerInfo(") : info.index("function Info.CreatePlayerSaveInfoByPlayerInfo(")]
    check("ServerMsg.FirePlayerInfoInit(player)" in init and "Info.SendPlayerInfo(player)" in init and "Net.FireNotifyPlayersOtherPlayerInfoInit" in init, f"[{place_name}] native initialization owns all foundation notifications")

    manager = (server / "ServerGameManager/init.luau").read_text(encoding="utf-8")
    add = manager[manager.index("function Manager.AddPlayer(") : manager.index("function Manager.SavePlayer(")]
    check(add.index("AcquirePlayerSaveInfo") < add.index("Context.ResolveConfig") < add.index("Info.InitPlayerInfo"), f"[{place_name}] final player configuration precedes published initialization")
    check("Info.SendPlayerInfo" not in add, f"[{place_name}] root does not duplicate initial native notice")

    store = (server / "ServerPlayerSaveStore.luau").read_text(encoding="utf-8")
    check("SaveRules.Validate(current)" in store and "Migrate" not in store and "VersionUpdate" not in store, f"[{place_name}] current save is validated directly without legacy migration")
    migration = (server / "PlayerSaveInfoVersionUpdateTool/init.luau").read_text(encoding="utf-8")
    check("PlayerSaveInfoVersionUpdate1" not in migration and "PlayerSaveInfoVersionUpdate2" not in migration and "Rules.Validate(value)" in migration, f"[{place_name}] framework reserved entry registers no migration steps")
    check("GameConfig.PlayerSaveInfoDataVersion = 0" in config and "GameConfig.SaveVersion" not in config, f"[{place_name}] first release keeps foundation initial version without a duplicate version constant")
    check(not (server / "PlayerSaveInfoVersionUpdateTool/PlayerSaveInfoVersionUpdate2.luau").exists(), f"[{place_name}] no new save-version migration module")

    client = (place_dir / "ReplicatedStorage/Scripts/Client/ClientGameManager.luau").read_text(encoding="utf-8")
    check("StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)" in client, f"[{place_name}] foundation disables native backpack")

    chat = (server / "ServerGameManager/ServerPlayerChatCommandManager.luau").read_text(encoding="utf-8")
    check("defaultPlayerSaveInfo = Config.CreateDefaultPlayerSaveInfo()" in chat and "gameStartPlaceId = Config.LobbyPlaceId" in chat, f"[{place_name}] reset teleport uses native save and LobbyPlaceId")

    analytics = (server / "AnalyticsTool.luau").read_text(encoding="utf-8")
    check("function Analytics.Flush(" in analytics and "function Analytics.Close(" in analytics and "Analytics.Close(deadline)" in manager, f"[{place_name}] analytics has owner-coordinated flush and deadline")

    server_config = (server / "ServerConfig.luau").read_text(encoding="utf-8")
    check("local ServerConfig = {}" in server_config and "return ServerConfig" in server_config and "table.freeze" not in server_config, f"[{place_name}] reference server config module shape")

# Lobby-only vs Game-only isolation boundaries
lobby_server = ROOT / "Scripts/ServerStorage/Scripts"
lobby_client = ROOT / "Scripts/ReplicatedStorage/Scripts/Client"
check(not (lobby_server / "ProcessingManager.luau").exists(), "[Lobby] ProcessingManager must not exist in Lobby")
check(not (lobby_client / "ClientProcessingManager.luau").exists(), "[Lobby] ClientProcessingManager must not exist in Lobby")
check(not (lobby_server / "ServerGameSceneManager.luau").exists(), "[Lobby] ServerGameSceneManager must not exist in Lobby")
check(not (lobby_client / "ClientGameSceneManager.luau").exists(), "[Lobby] ClientGameSceneManager must not exist in Lobby")
check((lobby_server / "Lobby/ServerLobbyTeamAreaManager.luau").is_file(), "[Lobby] ServerLobbyTeamAreaManager must exist in Lobby")
check((lobby_server / "Lobby/ServerLobbySceneManager.luau").is_file(), "[Lobby] ServerLobbySceneManager must exist in Lobby")
check((lobby_client / "Lobby/ClientLobbyTeamAreaManager.luau").is_file(), "[Lobby] ClientLobbyTeamAreaManager must exist in Lobby")
check((lobby_client / "Lobby/ClientLobbySceneManager.luau").is_file(), "[Lobby] ClientLobbySceneManager must exist in Lobby")

game_server = ROOT / "Scripts-Game/ServerStorage/Scripts"
game_client = ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client"
check((game_server / "ProcessingManager.luau").is_file(), "[Game] ProcessingManager must exist in Game")
check((game_client / "ClientProcessingManager.luau").is_file(), "[Game] ClientProcessingManager must exist in Game")
check((game_server / "ServerGameSceneManager.luau").is_file(), "[Game] ServerGameSceneManager must exist in Game")
check((game_client / "ClientGameSceneManager.luau").is_file(), "[Game] ClientGameSceneManager must exist in Game")
check(not (game_server / "Lobby").exists(), "[Game] Lobby server modules must not exist in Game")
check(not (game_client / "Lobby").exists(), "[Game] Lobby client modules must not exist in Game")

processing = (game_client / "ClientProcessingManager.luau").read_text(encoding="utf-8")
check('WaitForChild("GameScreenGui")' not in processing and "Own(gui)" not in processing, "[Game] Processing must not own global GUI")
for path in ("Scripts-Game/ServerStorage/Scripts/ProcessingManager.luau", "Scripts-Game/ReplicatedStorage/Scripts/Client/ClientProcessingManager.luau"):
    source = (ROOT / path).read_text(encoding="utf-8")
    check("DataStoreService" not in source and "Players.PlayerAdded" not in source and "Players.PlayerRemoving" not in source, "Processing must not own player persistence/lifecycle")

print(f"PASS: {checks} dual-place reference module/API and boundary contracts")
