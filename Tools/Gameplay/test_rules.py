"""Run production coverage/save/lease rules with Lune; only service boundaries are mocked."""
from pathlib import Path
import json
import re
import subprocess
import sys
import openpyxl
ROOT=Path(__file__).resolve().parents[2]

def verify_data_tables_primary_key():
    excel_files = sorted(path for path in (ROOT / "ExcelData").glob("*.xlsx") if not path.name.startswith("~$"))
    assert excel_files, "ExcelData/*.xlsx must not be empty"
    for xlsx_path in excel_files:
        wb = openpyxl.load_workbook(xlsx_path, data_only=True)
        ws = wb.active
        assert ws.cell(1, 1).value == "id", f"{xlsx_path.name}: first column name must be 'id', got {ws.cell(1, 1).value!r}"
        assert ws.cell(2, 1).value == "int", f"{xlsx_path.name}: first column type must be 'int', got {ws.cell(2, 1).value!r}"
        seen = set()
        row_count = 0
        for r in range(4, ws.max_row + 1):
            row_vals = [ws.cell(r, c).value for c in range(1, ws.max_column + 1)]
            if not any(v is not None for v in row_vals):
                continue
            val = row_vals[0]
            assert isinstance(val, int) and not isinstance(val, bool) and val >= 1, (
                f"{xlsx_path.name} row {r}: id must be positive int, got {val!r}"
            )
            assert val not in seen, f"{xlsx_path.name} row {r}: duplicate id {val}"
            seen.add(val)
            row_count += 1
        assert row_count >= 1, f"{xlsx_path.name}: must contain at least 1 data row"

    json_files = sorted((ROOT / "JsonData").glob("*.json"))
    assert json_files, "JsonData/*.json must not be empty"
    for json_path in json_files:
        rows = json.loads(json_path.read_text(encoding="utf-8"))
        assert isinstance(rows, list) and len(rows) >= 1, f"{json_path.name}: must be a non-empty JSON array"
        seen = set()
        for idx, row in enumerate(rows, start=1):
            assert isinstance(row, dict) and row, f"{json_path.name}[{idx}]: row must be a non-empty object"
            first_key = next(iter(row.keys()))
            assert first_key == "id", f"{json_path.name}[{idx}]: first key must be 'id', got {first_key!r}"
            val = row["id"]
            assert isinstance(val, int) and not isinstance(val, bool) and val >= 1, (
                f"{json_path.name}[{idx}]: id must be positive int, got {val!r}"
            )
            assert val not in seen, f"{json_path.name}[{idx}]: duplicate id {val}"
            seen.add(val)
        found_any = False
        for cfg_root in ("Scripts", "Scripts-Game"):
            luau_path = ROOT / cfg_root / "ReplicatedStorage/Scripts/Shared/GameConfig" / (json_path.stem + ".luau")
            if not luau_path.exists():
                continue
            found_any = True
            luau_text = luau_path.read_text(encoding="utf-8")
            row_matches = list(re.finditer(r"(?m)^\t\[(\d+)\]\s*=\s*\{", luau_text))
            assert len(row_matches) == len(rows), f"{cfg_root}/{luau_path.name}: row count mismatch ({len(row_matches)} vs {len(rows)})"
            luau_seen = set()
            for idx, (row_match, json_row) in enumerate(zip(row_matches, rows), start=1):
                block_start = row_match.end()
                block_end = row_matches[idx].start() if idx < len(row_matches) else len(luau_text)
                block_text = luau_text[block_start:block_end]
                id_match = re.search(r"(?m)^\t\t\[\"id\"\]\s*=\s*([^,\r\n]+)", block_text)
                assert id_match is not None, f"{cfg_root}/{luau_path.name}[{idx}]: missing 'id' field"
                field_val = id_match.group(1).strip()
                assert field_val.isdigit() and int(field_val) >= 1, (
                    f"{cfg_root}/{luau_path.name}[{idx}]: id must be positive int, got {field_val!r}"
                )
                id_val = int(field_val)
                assert id_val not in luau_seen, f"{cfg_root}/{luau_path.name}[{idx}]: duplicate id {id_val}"
                luau_seen.add(id_val)
                assert id_val == json_row["id"], (
                    f"{cfg_root}/{luau_path.name}[{idx}]: id mismatch ({id_val} vs {json_row['id']})"
                )
        assert found_any, f"Missing Luau module for {json_path.name} in Scripts or Scripts-Game"
    print(f"PASS: Data table primary key gate ({len(excel_files)} xlsx, {len(json_files)} json/luau)")

verify_data_tables_primary_key()
OUT=ROOT/".cache"/"ragdoll-rules"
OUT.mkdir(parents=True,exist_ok=True)
(OUT/"NumberExtension.luau").write_text((ROOT/"Scripts-Game/ReplicatedStorage/Core/Scripts/Shared/NumberExtension.luau").read_text(encoding="utf-8"),encoding="utf-8")
shared=ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Shared"
server=ROOT/"Scripts-Game/ServerStorage/Scripts"
(OUT/"FoundationDateBoundary.luau").write_text((ROOT/"Tools/Gameplay/FoundationDateBoundary.luau").read_text(encoding="utf-8"),encoding="utf-8")
(OUT/"GameConfig").mkdir(parents=True,exist_ok=True)
for data_name in ("WeaponData","CarryToolData","BruteWeaponData","BruteCarryToolData","PersonalAbilityData","AutomationFacilityData","PermanentItemData","BulletPassiveData","PermanentUpgradeData","SettlementDiamondData","WhiteBodyData","HorrorDayData"):
    (OUT/"GameConfig"/(data_name+".luau")).write_text((shared/"GameConfig"/(data_name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
for name in ("GameConfig","GameData","GameTexts","GameTypes","Hints","SaveRules","PlayerProfileRules","PaintSurface","StrokePath","VisualRules","CurvedSurface","BodySurfaceData","PhysicsConfig","CarryLayoutRules","PaintBodyPose","PaintRotation","BodyPlacementMarkers","RuneGlyphData","RuneStampRules","ThrowArc","AutomationRules","WorldInteractionRules","AutoRunePattern","RuneStudioStore","RuneTotemConfig","RuneTotemMaskData","GunStrafeRules","BulletPassiveRules"):
    src_path=(shared/"GameConfig"/"init.luau") if name == "GameConfig" else (shared/(name+".luau"))
    text=src_path.read_text(encoding="utf-8")
    text=text.replace('require(game:GetService("ReplicatedStorage").Core.Scripts.Shared.NumberExtension)', "require('./NumberExtension')")
    text=text.replace("require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)", "require('./NumberExtension')")
    for dep in ("GameConfig","GameData","GameTexts","GameTypes","Hints","SaveRules","PlayerProfileRules","PaintSurface","CurvedSurface","BodySurfaceData","PhysicsConfig","CarryLayoutRules","PaintBodyPose","PaintRotation","BodyPlacementMarkers","RuneGlyphData","RuneStampRules","ThrowArc","AutomationRules","WorldInteractionRules","VisualRules","AutoRunePattern","RuneStudioStore","RuneTotemConfig","RuneTotemMaskData","BulletPassiveRules"):
        text=text.replace("require(script.Parent."+dep+")", "require('./"+dep+"')")
    if name == "GameData":
        for data_name in ("WeaponData","CarryToolData","BruteWeaponData","BruteCarryToolData","PersonalAbilityData","AutomationFacilityData","BulletPassiveData","WhiteBodyData"):
            text=text.replace("require(script.Parent.GameConfig."+data_name+")", "require('./GameConfig/"+data_name+"')")
        text="local Color3=require('@lune/roblox').Color3\n"+text
    if name == "GameConfig":
        start=text.index('local replicatedStorage:')
        end=text.index('--游戏版本')
        text=text[:start]+"local D=require('./FoundationDateBoundary')\nlocal DateTimeExtension,DateTime=D.DateTimeExtension,D.DateTime\n"+text[end:]
        for data_name in ("PermanentItemData","PermanentUpgradeData","SettlementDiamondData","HorrorDayData"):
            text=text.replace(f"require(script.{data_name})", f"require('./GameConfig/{data_name}')")
        text="local Color3=require('@lune/roblox').Color3\nlocal Vector3=require('@lune/roblox').Vector3\nlocal game={GameId=0,PlaceId=0}\n"+text
    if name in ("PaintSurface","StrokePath","VisualRules","CurvedSurface","BodySurfaceData","PhysicsConfig","CarryLayoutRules","PaintBodyPose","PaintRotation","BodyPlacementMarkers","RuneStampRules","ThrowArc","AutomationRules","AutoRunePattern","RuneStudioStore","RuneTotemConfig","GunStrafeRules"):
        text="local roblox=require('@lune/roblox')\nlocal Vector2,Vector3,CFrame,Color3,Enum=roblox.Vector2,roblox.Vector3,roblox.CFrame,roblox.Color3,roblox.Enum\n"+text
    (OUT/(name+".luau")).write_text(text,encoding="utf-8")
(OUT/"test_throw_arc.luau").write_text((ROOT/"Tools/Gameplay/test_throw_arc.luau").read_text(encoding="utf-8"),encoding="utf-8")
upgrade_rules = shared / "PersonalUpgradeRules.luau"
(OUT / upgrade_rules.name).write_text("local R=require('@lune/roblox')\nlocal Vector2,Vector3=R.Vector2,R.Vector3\n" + upgrade_rules.read_text(encoding="utf-8").replace("require(script.Parent.GameConfig)", "require('./GameConfig')").replace("require(script.Parent.GameData)", "require('./GameData')").replace("require(script.Parent.PlayerProfileRules)", "require('./PlayerProfileRules')"), encoding="utf-8")
brute_upgrade_rules = shared / "BruteUpgradeRules.luau"
(OUT / brute_upgrade_rules.name).write_text(brute_upgrade_rules.read_text(encoding="utf-8").replace("require(script.Parent.GameConfig)", "require('./GameConfig')").replace("require(script.Parent.GameData)", "require('./GameData')"), encoding="utf-8")
bullet_hitbox_src = (shared / "BulletHitbox.luau").read_text(encoding="utf-8")
(OUT / "BulletHitbox.luau").write_text(
    "local R=require('@lune/roblox')\nlocal Vector3,CFrame,Enum=R.Vector3,R.CFrame,R.Enum\nlocal RaycastParams={new=function() return {} end}\nlocal GameConfig=require('./GameConfig')\n"
    + bullet_hitbox_src[bullet_hitbox_src.index("local BulletHitbox ="):],
    encoding="utf-8",
)
# 搬运预算和交接使用生产实现，替代 Studio 服务与场景对象。
carry_dir = ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/WhiteBodyPresentationManager"
motion = (carry_dir/"CarryMotion.luau").read_text(encoding="utf-8")
spring = (carry_dir/"Spring.luau").read_text(encoding="utf-8")
(OUT/"CarrySpring.luau").write_text("local Vector3=require('@lune/roblox').Vector3\n"+spring,encoding="utf-8")
carry = (ROOT/"Scripts-Game/ServerStorage/Scripts/Carry.luau").read_text(encoding="utf-8")
agents = (ROOT/"Scripts-Game/ServerStorage/Scripts/AutomationAgents.luau").read_text(encoding="utf-8")
carry_test = (ROOT/"Tools/Gameplay/test_client_carry.luau").read_text(encoding="utf-8")
(OUT/"test_client_carry.luau").write_text(
    carry_test.replace("-- INSERT MOTION",motion[motion.index("local Motion = {}"):motion.index("return Motion")])
    .replace("-- INSERT VALIDATE",agents[agents.index("local function ValidateCarryingIds"):agents.index("local function SyncBruteWeaponIdle")])
    .replace("-- INSERT CARRY",carry[carry.index("function Carry.LogicalTorso"):carry.index("function Carry.Static")]),
    encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_client_carry.luau")],cwd=ROOT,check=True)

upgrade_test = ROOT / "Tools/Gameplay/test_personal_upgrades.luau"
melee_hitbox = shared / "MeleeHitbox.luau"
(OUT / melee_hitbox.name).write_text(
    "local Vector3=require('@lune/roblox').Vector3\n"
    + melee_hitbox.read_text(encoding="utf-8").replace("require(script.Parent.GameConfig)", "require('./GameConfig')"),
    encoding="utf-8",
)
(OUT / upgrade_test.name).write_text(upgrade_test.read_text(encoding="utf-8"), encoding="utf-8")
subprocess.run(["lune", "run", str(OUT / upgrade_test.name)], cwd=ROOT, check=True)
subprocess.run(["lune","run",str(OUT/"test_throw_arc.luau")],cwd=ROOT,check=True)
def run_hit_feedback_tests():
    # Execute production hit rules and rendering against real Lune instances; only services are replaced.
    (OUT/"HitFeedbackRules.luau").write_text((shared/"HitFeedbackRules.luau").read_text(encoding="utf-8"),encoding="utf-8")
    text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/HitPresentation.luau").read_text(encoding="utf-8")
    start=text.index('local ReplicatedStorage =')
    end=text.index('local Presentation =')
    text=text[:start]+"local R=require('@lune/roblox')\nlocal Instance,Enum,CFrame,Vector3=R.Instance,R.Enum,R.CFrame,R.Vector3\nlocal workspace=require('./HitPresentationBoundary')\nlocal Config=require('./GameConfig')\nlocal Rules=require('./HitFeedbackRules')\nlocal ModelTemplates={FindEffectInstance=function(name) if name=='LivingOrganismImpact' then local part=Instance.new('Part') return part end return nil end}\n"+text[end:]
    text=text.replace("host.Parent = workspace", "host.Parent = workspace.world")
    (OUT/"HitPresentation.luau").write_text(text,encoding="utf-8")
    for name in ("HitPresentationBoundary","test_hit_feedback"):
        (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
    subprocess.run(["lune","run",str(OUT/"test_hit_feedback.luau")],cwd=ROOT,check=True)

    combat_src = (ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/Processing/ClientCombatController.luau").read_text(encoding="utf-8")
    combat_prefix = (
        "local R=require('@lune/roblox')\n"
        "local Vector3,CFrame,Enum=R.Vector3,R.CFrame,R.Enum\n"
        "local B=require('./AttackFeedbackBoundary')\n"
        "local Players,task,GuiService={LocalPlayer=B.player,GetPlayers=B.Players.GetPlayers,GetPlayerByUserId=B.Players.GetPlayerByUserId},B.task,B.GuiService\n"
        "local workspace,player,Net,Config,HitRules,Sound=B.workspace,B.player,B.Net,require('./GameConfig'),require('./HitFeedbackRules'),B.Sound or {Play=function()end}\n"
        "local UIManager=B.UIManager\n"
        "local Types=require('./GameTypes')\n"
        "local PersonalRules=require('./PersonalUpgradeRules')\n"
        "local MeleeHitbox=require('./MeleeHitbox')\n"
    )
    (OUT / "ClientCombatController.luau").write_text(
        combat_prefix + combat_src[combat_src.index("export type Callbacks ="):],
        encoding="utf-8",
    )
    source=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/ClientProcessingManager.luau").read_text(encoding="utf-8")
    start=source.index("function Client.IsCombatInputAllowed(")
    end=source.index("function Client.RequestPaintEnd(",start)
    input_start=source.index("function Client.OnInput(")
    input_end=source.index("function Client.ResetPaintView(",input_start)
    combat_cb_start=source.index("CombatCallbacks = function(")
    combat_cb_end=source.index("HudCallbacks = function(",combat_cb_start)
    prefix=(
        "local R=require('@lune/roblox')\n"
        "local Vector2,Vector3,CFrame,Enum=R.Vector2,R.Vector3,R.CFrame,R.Enum\n"
        "local B=require('./AttackFeedbackBoundary')\n"
        "local Players,task,GuiService={LocalPlayer=B.player,GetPlayers=B.Players.GetPlayers,GetPlayerByUserId=B.Players.GetPlayerByUserId},B.task,B.GuiService\n"
        "local workspace,player,Net,Config,HitRules,Sound=B.workspace,B.player,B.Net,require('./GameConfig'),require('./HitFeedbackRules'),B.Sound or {Play=function()end}\n"
        "local UIManager=B.UIManager\n"
        "local GameData=require('./GameData')\n"
        "local Types=require('./GameTypes')\n"
        "local PersonalRules=require('./PersonalUpgradeRules')\n"
        "local MeleeHitbox=require('./MeleeHitbox')\n"
        "local ClientPaintController={SnapshotBatch=function() return {} end,SyncLocalProgressFromServer=function() end,TriggerCompletionRitual=function() end,FollowAltarBatch=function() end,HandleInputBegan=function() return false end,HandleInputMoved=function() end,HandleInputEnded=function() end}\n"
        "local ClientCombatController=require('./ClientCombatController')\n"
        "local ClientHudAndNoticeController={}\n"
        "local paintEnv={}\n"
        "local positions={}\n"
        "local function AsPaintState(self) return self end\n"
        "local function AsCombatState(self) return self end\n"
        "local function AsHudState(self) return self end\n"
        "local function PaintCallbacks() return {} end\n"
        "local function HudCallbacks() return {} end\n"
        "local CombatCallbacks\n"
        "local Client={}\n"
    )
    (OUT/"AttackFeedbackClient.luau").write_text(prefix+source[start:end]+source[input_start:input_end]+source[combat_cb_start:combat_cb_end]+"\nreturn Client\n",encoding="utf-8")
    gun_combat_src = (server / "ServerGunCombat.luau").read_text(encoding="utf-8")
    gun_combat_prefix = """local R = require('@lune/roblox')
local Vector3, CFrame, Enum = R.Vector3, R.CFrame, R.Enum
local B = require('./AttackFeedbackBoundary')
local Players, workspace, RaycastParams = B.Players, B.workspace, B.RaycastParams
local NumberExtension = require('./NumberExtension')
local Config = require('./GameConfig')
local GameData = require('./GameData')
local Types = require('./GameTypes')
local Net = B.Net
local PersonalRules = require('./PersonalUpgradeRules')
local BulletPassiveRules = require('./BulletPassiveRules')
local ProfileRules = require('./PlayerProfileRules')
local NPC = B.NPC
local function ScalePlayerDirectDamage(_actorPlayer, baseDamage)
	return baseDamage
end
"""
    (OUT / "ServerGunCombat.luau").write_text(
        gun_combat_prefix + gun_combat_src[gun_combat_src.index("local ServerGunCombat = {}"):],
        encoding="utf-8",
    )
    carry_ctrl_src = (server / "Processing/CarryThrowController.luau").read_text(encoding="utf-8")
    carry_ctrl_prefix = """local B = require('./AttackFeedbackBoundary')
local R = require('@lune/roblox')
local Vector3, CFrame = R.Vector3, R.CFrame
local workspace, RaycastParams = B.workspace, B.RaycastParams
local Carry, Ground = B.Carry, B.Ground
local Config = require('./GameConfig')
local GameData = require('./GameData')
local GameTexts = require('./GameTexts')
local Types = require('./GameTypes')
local Physics = require('./PhysicsConfig')
local Surface = require('./PaintSurface')
local ThrowArc = require('./ThrowArc')
local PersonalRules = require('./PersonalUpgradeRules')
local HttpService, ModelTemplates, BodyPlacementMarkers, Scene, NPC, Ragdoll = {}, {}, {}, {}, {}, {}
local Players, Net = { GetPlayers = function() return {} end }, { Broadcast = function() end }
local Random = { new = function() return {} end }
"""
    (OUT / "CarryThrowController.luau").write_text(
        carry_ctrl_prefix + carry_ctrl_src[carry_ctrl_src.index("export type DepositBatch ="):],
        encoding="utf-8",
    )
    source=(server/"ProcessingManager.luau").read_text(encoding="utf-8")
    start=source.index("local function EnsureGunCombat(")
    end=source.index("function Manager.Paint(",start)
    throw_start = source.index("function Manager.Throw(")
    throw_end = source.index("function Manager.SyncPersonal(", throw_start)
    request_start = source.index("function Manager.OnRequest(")
    request_end = source.index("function Manager.ReleasePlayer(", request_start)
    carry_ctx_start = source.index("CarryCtx = function(")
    carry_ctx_end = source.index("\nreturn Manager", carry_ctx_start)
    server_prefix = """local B = require('./AttackFeedbackBoundary')
local R = require('@lune/roblox')
local Vector3, CFrame = R.Vector3, R.CFrame
local workspace, task, Net, NPC = B.workspace, B.task, B.Net, B.NPC
local Carry, Ground = B.Carry, B.Ground
local Config = require('./GameConfig')
local Physics = require('./PhysicsConfig')
local ThrowArc = require('./ThrowArc')
local PersonalRules = require('./PersonalUpgradeRules')
local GameData = require('./GameData')
local GameTexts = require('./GameTexts')
local Types = require('./GameTypes')
local NumberExtension = require('./NumberExtension')
local ServerGunCombat = require('./ServerGunCombat')
local StorageCageController, AutomationController, PaintSessionController = {}, {}, {}
local CarryThrowController = require('./CarryThrowController')
type DepositBatch = CarryThrowController.DepositBatch
local function CageCtx() return {} end
local function AutomationCtx() return {} end
local function PaintCtx() return {} end
local CarryCtx
local Manager = {}
"""
    (OUT / "AttackFeedbackServer.luau").write_text(
        server_prefix + source[start:end] + source[throw_start:throw_end] + source[request_start:request_end] + source[carry_ctx_start:carry_ctx_end] + "\nreturn Manager\n",
        encoding="utf-8",
    )
    gun = (ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/ClientGunController.luau").read_text(encoding="utf-8")
    reticle_start = gun.index("function ClientGunController.UpdateReticle(")
    reticle_end = gun.index("function ClientGunController.UpdateBullets(", reticle_start)
    update_start = gun.index("function ClientGunController.Update(")
    update_end = gun.index("function ClientGunController.OnRemoteBulletsFired(", update_start)
    gun_view_prefix = """local R = require('@lune/roblox')
local B = require('./AttackFeedbackBoundary')
local Players, localPlayer, workspace = B.Players, B.player, B.workspace
local Vector3, CFrame, Enum, UDim2 = R.Vector3, R.CFrame, R.Enum, R.UDim2
local Config = require('./GameConfig')
local PersonalRules = require('./PersonalUpgradeRules')
local CenterPosition = UDim2.fromScale(0.5, 0.5)
local function IsTouchPreferred() return true end
local function IsKeyboardAndMousePreferred() return false end
local function GetHorizontalDirection(x, z)
	local d = Vector3.new(x, 0, z)
	return if d.Magnitude < 0.0001 then Vector3.new(0, 0, -1) else d.Unit
end
local function GetAimDirectionFromViewport() return Vector3.new(0, 0, -1) end
local function GetAimDirectionFromCamera() return Vector3.new(0, 0, -1) end
local function GetEnvironmentRayParams() return {} end
local function ResolveHitscanAim() return { aimDirection = Vector3.new(0, 0, -1), facingDir = Vector3.new(0, 0, -1), lockedTargetId = nil } end
local function UpdateLoopedSounds() end
local ClientGunController = {}
"""
    (OUT / "AttackFeedbackGunView.luau").write_text(
        gun_view_prefix + gun[reticle_start:reticle_end] + gun[update_start:update_end] + "\nreturn ClientGunController\n",
        encoding="utf-8",
    )
    source = (ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/ManualThrowController/init.luau").read_text(encoding="utf-8")
    controller_prefix = """local B = require('./AttackFeedbackBoundary')
local R = require('@lune/roblox')
local Vector2, UDim2, Enum = R.Vector2, R.UDim2, R.Enum
local workspace, Players, Net = B.workspace, {LocalPlayer = B.player}, B.Net
local Config = require('./PhysicsConfig').ManualThrow
local PersonalRules = require('./PersonalUpgradeRules')
"""
    (OUT / "ManualThrowController.luau").write_text(
        controller_prefix + source[source.index("local Controller = {}"):],
        encoding="utf-8",
    )
    text=(shared/"ProcessingNet.luau").read_text(encoding="utf-8")
    prefix="local Types=require('./GameTypes')\nlocal Surface=require('./PaintSurface')\nlocal VisualRules=require('./VisualRules')\nlocal Curve=require('./CurvedSurface')\nlocal Config=require('./GameConfig')\nlocal GameData=require('./GameData')\nlocal requestEvent,notifyEvent={},{}\nlocal BodyPose=require('./PaintBodyPose')\n"
    (OUT/"VisualProtocol.luau").write_text(prefix+text[text.index('local Net ='):],encoding="utf-8")
    for name in ("AttackFeedbackBoundary","test_attack_feedback"):
        (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
    subprocess.run(["lune","run",str(OUT/"test_attack_feedback.luau")],cwd=ROOT,check=True)

if "--hit-only" in sys.argv:
    run_hit_feedback_tests()
    raise SystemExit(0)

(OUT/"PlayerSaveLeaseRules.luau").write_text((server/"PlayerSaveLeaseRules.luau").read_text(encoding="utf-8"),encoding="utf-8")
(OUT/"test_curved_surface.luau").write_text((ROOT/"Tools/Gameplay/test_curved_surface.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_curved_surface.luau")],cwd=ROOT,check=True)
text=(server/"ServerPlayerSaveStore.luau").read_text(encoding="utf-8")
start=text.index('local ServerStorage =')
end=text.index('type Record =')
text=text.replace('local Config = require(Shared:WaitForChild("GameConfig"))',"local Config = require('./GameConfig')")
text=text[:start]+"local Mock=require('./Mock')\nlocal HttpService=Mock.HttpService\nlocal DataStoreTool=Mock.DataStoreTool\nlocal SaveRules=require('./SaveRules')\nlocal Rules=require('./PlayerSaveLeaseRules')\nlocal task=require('@lune/task')\n"+text[end:]
(OUT/"ServerPlayerSaveStore.luau").write_text(text,encoding="utf-8")
text=(server/"Painting.luau").read_text(encoding="utf-8")
start=text.index('local ReplicatedStorage =')
end=text.index('local Painting =')
text="local roblox=require('@lune/roblox')\nlocal Vector2,Vector3,CFrame=roblox.Vector2,roblox.Vector3,roblox.CFrame\nlocal Enum=roblox.Enum\nlocal RaycastParams={new=function() return {} end}\nlocal workspace=require('./PaintingWorld')\nlocal Config=require('./GameConfig')\nlocal ProfileRules=require('./PlayerProfileRules')\nlocal PersonalRules=require('./PersonalUpgradeRules')\nlocal Types=require('./GameTypes')\nlocal Surface=require('./PaintSurface')\nlocal Curve=require('./CurvedSurface')\nlocal Rotation=require('./PaintRotation')\nlocal BodyPose=require('./PaintBodyPose')\nlocal TotemConfig=require('./RuneTotemConfig')\nlocal MaskData=require('./RuneTotemMaskData')\n"+text[end:]
(OUT/"Painting.luau").write_text(text,encoding="utf-8")
for name in ("PaintingWorld","test_painting","test_paint_rotation"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
client=ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client"
text=(client/"BodyPresentation.luau").read_text(encoding="utf-8")
prefix="local R=require('@lune/roblox')\nlocal CFrame,Vector3,Instance,Enum=R.CFrame,R.Vector3,R.Instance,R.Enum\nlocal workspace={Gravity=196.2}\nlocal GameConfig=require('./GameConfig')\nlocal Config=require('./PhysicsConfig')\nlocal Rotation=require('./PaintRotation')\nlocal Pose=require('./PaintBodyPose')\n"
(OUT/"BodyPresentation.luau").write_text(prefix+text[text.index("local Presentation={}"):],encoding="utf-8")
text=(client/"PaintBrushContact.luau").read_text(encoding="utf-8")
prefix="local R=require('@lune/roblox')\nlocal Vector2,Vector3,Enum,CFrame=R.Vector2,R.Vector3,R.Enum,R.CFrame\nlocal Config=require('./GameConfig')\nlocal Surface=require('./PaintSurface')\nlocal Curve=require('./CurvedSurface')\nlocal Rotation=require('./PaintRotation')\nlocal workspace=require('./PaintingWorld')\nlocal RaycastParams={new=function() return {} end}\n"
(OUT/"PaintBrushContact.luau").write_text(prefix+text[text.index("local Brush ="):],encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_paint_rotation.luau")],cwd=ROOT,check=True)
for name in ("Mock","test_rules"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_rules.luau")],cwd=ROOT,check=True)

text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/CharacterPresentation.luau").read_text(encoding="utf-8")
start=text.index("local Players =")
end=text.index("local Presentation =")
text=text[:start]+"local Boundary=require('./WeaponPresentationBoundary')\nlocal Players=Boundary.Players\nlocal Instance,Enum,CFrame=Boundary.Instance,Boundary.Enum,Boundary.CFrame\nlocal Config=require('./GameConfig')\nlocal PersonalRules=require('./PersonalUpgradeRules')\n"+text[end:]
(OUT/"CharacterPresentation.luau").write_text(text,encoding="utf-8")
for name in ("WeaponPresentationBoundary","test_weapon_presentation"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_weapon_presentation.luau")],cwd=ROOT,check=True)
def write_model_templates(out_name, rs_expr):
    src = (shared / "ModelTemplates.luau").read_text(encoding="utf-8")
    body = src[src.index("local ModelTemplates = {}"):].replace(":WaitForChild(", ":FindFirstChild(")
    (OUT / out_name).write_text(f"local ReplicatedStorage = {rs_expr}\n" + body, encoding="utf-8")

write_model_templates("ClientPreloadModelTemplates.luau", "require('./ClientPreloadBoundary').ReplicatedStorage")
preloader_src=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/ClientPreloadManager/AssetPreloader.luau").read_text(encoding="utf-8")
preloader_prefix="local task=require('@lune/task')\nlocal B=require('./ClientPreloadBoundary')\nlocal ContentProvider,RunService=B.ContentProvider,B.RunService\nlocal Instance,Enum,UDim2,warn=B.Instance,B.Enum,B.UDim2,B.warn\n"
(OUT/"AssetPreloader.luau").write_text(preloader_prefix+preloader_src[preloader_src.index("local AssetPreloader = {}"):],encoding="utf-8")

warmup_src=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/ClientPreloadManager/AssetWarmup.luau").read_text(encoding="utf-8")
warmup_src=warmup_src.replace("workspace.CurrentCamera", "B.GetCurrentCamera()").replace("clone:PivotTo(EffectWarmupPose)", "B.PivotTo(clone, EffectWarmupPose)")
warmup_prefix="local task=require('@lune/task')\nlocal B=require('./ClientPreloadBoundary')\nlocal Players,RunService,workspace=B.Players,B.RunService,B.workspace\nlocal Instance,Vector3,CFrame,Enum,UDim2=B.Instance,B.Vector3,B.CFrame,B.Enum,B.UDim2\n"
(OUT/"AssetWarmup.luau").write_text(warmup_prefix+warmup_src[warmup_src.index("local AssetWarmup = {}"):],encoding="utf-8")

manifest_src=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/ClientPreloadManager/ClientPreloadManifest.luau").read_text(encoding="utf-8")
manifest_prefix="local B=require('./ClientPreloadBoundary')\nlocal ReplicatedStorage,Lighting,SoundService=B.ReplicatedStorage,B.Lighting,B.SoundService\nlocal Config=require('./GameConfig')\nlocal GameData=require('./GameData')\nlocal ModelTemplates=require('./ClientPreloadModelTemplates')\nlocal TotemConfig=require('./RuneTotemConfig')\n"
(OUT/"ClientPreloadManifest.luau").write_text(manifest_prefix+manifest_src[manifest_src.index("local Manifest = {}"):],encoding="utf-8")

text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/ClientPreloadManager/init.luau").read_text(encoding="utf-8")
prefix="local B=require('./ClientPreloadBoundary')\nlocal Players=B.Players\nlocal AssetPreloader=require('./AssetPreloader')\nlocal AssetWarmup=require('./AssetWarmup')\nlocal Manifest=require('./ClientPreloadManifest')\n"
(OUT/"ClientPreloadManager.luau").write_text(prefix+text[text.index("local Manager = {}"):],encoding="utf-8")
for name in ("ClientPreloadBoundary","test_client_preload"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_client_preload.luau")],cwd=ROOT,check=True)

subprocess.run(["lune","run",str(OUT/"test_painting.luau")],cwd=ROOT,check=True)

# Exercise the complete production request dispatcher with real painting rules.
paint_session_src=(server/"Processing/PaintSessionController.luau").read_text(encoding="utf-8")
paint_session_prefix=(
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Enum=R.CFrame,R.Vector3,R.Enum\n"
    "local B=require('./PaintRequestBoundary')\n"
    "local Net,workspace,Scene=B.Net,B.workspace,B.Scene\n"
    "local Players,HttpService={GetPlayers=function() return {} end},{GenerateGUID=function() return 'guid' end}\n"
    "local Config=require('./GameConfig')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Types=require('./GameTypes')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local VisualRules=require('./VisualRules')\n"
    "local Surface=require('./PaintSurface')\n"
    "local BodyPose=require('./PaintBodyPose')\n"
    "local PaintRotation=require('./PaintRotation')\n"
    "local CurvedSurface=require('./CurvedSurface')\n"
    "local RuneTotemConfig=require('./RuneTotemConfig')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BodyPlacementMarkers=require('./BodyPlacementMarkers')\n"
    "local Carry,PersonalMovement={},{}\n"
    "local Painting=require('./Painting')\n"
    "local Random={new=function() return {} end}\n"
)
(OUT/"PaintSessionController.luau").write_text(paint_session_prefix+paint_session_src[paint_session_src.index("export type Context ="):],encoding="utf-8")
source=(server/"ProcessingManager.luau").read_text(encoding="utf-8")
prefix="local CFrame=require('@lune/roblox').CFrame\nlocal Config=require('./GameConfig')\nlocal GameData=require('./GameData')\nlocal Painting=require('./Painting')\nlocal PaintRotation=require('./PaintRotation')\nlocal Surface=require('./PaintSurface')\nlocal NumberExtension=require('./NumberExtension')\nlocal PersonalRules=require('./PersonalUpgradeRules')\nlocal AutomationAgents={New=function() return nil end,SyncUnlocked=function() end,Step=function() return false end,Destroy=function() end}\nlocal ServerGunCombat={new=function() return {BindWeaponTool=function() end,OnFireBullets=function() end,OnBulletHit=function() end,SetShootingState=function() end,OnPlayerRemoving=function() end} end}\nlocal HorrorManager={new=function() return {AddPlayer=function() end,RemovePlayer=function() end,OnCharacterAdded=function() end,OnPlayerDied=function() end,GetSpawnCFrame=function(_,_,d) return d end,IsPlayerDead=function() return false end,IsPlayerWallLocked=function() return false end,GetCombatTarget=function() return nil end,DamageCombatTarget=function() return false end,GetCombatTargetsInRadius=function() return {} end,ApplyMeleeHit=function() return false end,Step=function() end,Destroy=function() end} end}\nlocal StorageCageController={}\nlocal AutomationController={}\nlocal PotionEconomyController={}\nlocal CarryThrowController={}\nlocal PaintSessionController=require('./PaintSessionController')\nlocal B=require('./PaintRequestBoundary')\nlocal Net,workspace,Scene=B.Net,B.workspace,B.Scene\nlocal ServerMsg={ConnectPlayerPermanentDataChanged=function() return {Disconnect=function() end} end}\nlocal Random={new=function() return {} end}\n"
(OUT/"PaintRequestManager.luau").write_text(prefix+source[source.index('type PlayerData ='):],encoding="utf-8")
for name in ("PaintRequestBoundary","test_paint_requests"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_paint_requests.luau")],cwd=ROOT,check=True)


text=(server/"Replication.luau").read_text(encoding="utf-8")
start=text.index('local ReplicatedStorage =')
end=text.index('local Replication =')
text="local Types=require('./GameTypes')\nlocal Net=require('./ReplicationNet')\n"+text[end:]
(OUT/"Replication.luau").write_text(text,encoding="utf-8")
for name in ("ReplicationNet","test_replication"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_replication.luau")],cwd=ROOT,check=True)
text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/PotionShelfView.luau").read_text(encoding="utf-8")
write_model_templates("PotionShelfModelTemplates.luau", "require('./test_potion_shelf').Boundary.ReplicatedStorage")
prefix="""local R=require('@lune/roblox')
local Instance,Vector3=R.Instance,R.Vector3
local B=require('./test_potion_shelf').Boundary
local ReplicatedStorage,workspace=B.ReplicatedStorage,B.workspace
local ModelTemplates=require('./PotionShelfModelTemplates')
local VisualRules=require('./VisualRules')
"""
text=text[text.index("local View ="):]
text=text.replace('ReplicatedStorage.UI:WaitForChild("PotionShelfCountGui")', 'ReplicatedStorage.UI.PotionShelfCountGui')
for model in ("bottle.model", "model"):
    text=text.replace(f"{model}:GetPivot()",f"{model}.WorldPivot").replace(f"{model}:PivotTo(",f"B.PivotTo({model}, ")
(OUT/"PotionShelfView.luau").write_text(prefix+text,encoding="utf-8")
(OUT/"test_potion_shelf.luau").write_text((ROOT/"Tools/Gameplay/test_potion_shelf.luau").read_text(encoding="utf-8"),encoding="utf-8")
(OUT/"run_potion_shelf.luau").write_text("require('./test_potion_shelf').Run(require('./PotionShelfView'))\n",encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"run_potion_shelf.luau")],cwd=ROOT,check=True)
(OUT/"test_stroke_path.luau").write_text((ROOT/"Tools/Gameplay/test_stroke_path.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_stroke_path.luau")],cwd=ROOT,check=True)
# Execute extracted UI managers with real Lune GUI instances; each simulated client owns a pair.
for name in ("PaintFaceGuiManager", "PaintCellFrameManager"):
    source=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/UIManager"/(name+".luau")).read_text(encoding="utf-8")
    prefix="local R=require('@lune/roblox')\nlocal Vector2,UDim2,Color3=R.Vector2,R.UDim2,R.Color3\nlocal B=require('./StrokeViewBoundary')\nlocal Players,ReplicatedStorage,AssetService,Content=B.Players,B.ReplicatedStorage,B.AssetService,B.Content\nlocal Config=require('./GameConfig')\nlocal RuneGlyphs=require('./RuneGlyphData')\n"
    (OUT/(name+".luau")).write_text(prefix+source[source.index('local Manager ='):],encoding="utf-8")
(OUT/"PaintUIBoundary.luau").write_text("local F=require('./PaintFaceGuiManager')\nlocal C=require('./PaintCellFrameManager')\nreturn {GetPaintFaceGuiManager=function() return F.new() end,GetPaintCellFrameManager=function() return C.new() end}\n",encoding="utf-8")
text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/PaintView.luau").read_text(encoding="utf-8")
start=text.index('local View =')
text="local Roblox=require('@lune/roblox')\nlocal Vector2,Vector3,UDim2,ColorSequence,ColorSequenceKeypoint,NumberSequence,NumberSequenceKeypoint,NumberRange=Roblox.Vector2,Roblox.Vector3,Roblox.UDim2,Roblox.ColorSequence,Roblox.ColorSequenceKeypoint,Roblox.NumberSequence,Roblox.NumberSequenceKeypoint,Roblox.NumberRange\nlocal Boundary=require('./StrokeViewBoundary')\nlocal Players,ReplicatedStorage=Boundary.Players,Boundary.ReplicatedStorage\nlocal Config=require('./GameConfig')\nlocal Types=require('./GameTypes')\nlocal Surface=require('./PaintSurface')\nlocal Curve=require('./CurvedSurface')\nlocal RuneRules=require('./RuneStampRules')\nlocal MaskData=require('./RuneTotemMaskData')\nlocal TotemConfig=require('./RuneTotemConfig')\nlocal ModelTemplates={GetCategory=function() return nil end}\nlocal CurvedView={}\nlocal Ritual={Play=function() return nil end,Cancel=function() end}\nlocal PaintEffects2D={Canvas=function() return nil end,Prewarm=function() end,EmitStrokeSpark=function() end,EmitFlowMote=function() end,PlayRegionBurst=function() end,BurstAt=function() end,UpdateRangeRing=function() end,HideRangeRing=function() end,Destroy=function() end}\nlocal UIManager=require('./PaintUIBoundary')\n"+text[start:]
(OUT/"PaintView.luau").write_text(text,encoding="utf-8")
for name in ("StrokeViewBoundary","test_stroke_view"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_stroke_view.luau")],cwd=ROOT,check=True)

text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/VisualUpload.luau").read_text(encoding="utf-8")
start=text.index('local Upload=')
text="local Config=require('./GameConfig')\nlocal Types=require('./GameTypes')\nlocal Net=require('./VisualNet')\nlocal BodyPose=require('./PaintBodyPose')\n"+text[start:]
(OUT/"VisualUpload.luau").write_text(text,encoding="utf-8")
for name in ("VisualNet","test_visual_sync"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
text=(shared/"ProcessingNet.luau").read_text(encoding="utf-8")
text="local Types=require('./GameTypes')\nlocal Surface=require('./PaintSurface')\nlocal VisualRules=require('./VisualRules')\nlocal Curve=require('./CurvedSurface')\nlocal Config=require('./GameConfig')\nlocal requestEvent,notifyEvent={},{}\nlocal BodyPose=require('./PaintBodyPose')\n"+text[text.index('local Net ='):]
(OUT/"VisualProtocol.luau").write_text(text,encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_visual_sync.luau")],cwd=ROOT,check=True)
(OUT/"PaintView.luau").write_text((OUT/"PaintView.luau").read_text(encoding="utf-8").replace("local CurvedView={}", "local CurvedView={new=function() return {Bind=function() end,Apply=function() end,Remove=function() end,ReleaseMirrors=function() end,Destroy=function() end,SetTotem=function() end,SetAlwaysVisible=function() end,ActivateAll=function() return 0 end,SetWaveProgress=function() end,ApplyDot=function(_,_,rx,ry,r) return if MaskData.HasAnyValidCell(MaskData.Get(),rx,ry,r) then 1 else 0 end,IsReady=function() return true end,Warmup=function() end,Prewarm=function() end,Update=function() end,SetSacrifice=function() end,CompleteRegionParts=function() end,SampleFlowPeakPoint=function() return nil,nil,nil end,SetAssistPart=function() return false end,GetAssistColor=function() return nil end} end}"),encoding="utf-8")
(OUT/"test_curved_visual_pipeline.luau").write_text((ROOT/"Tools/Gameplay/test_curved_visual_pipeline.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_curved_visual_pipeline.luau")],cwd=ROOT,check=True)
(OUT/"test_table_body_pose.luau").write_text((ROOT/"Tools/Gameplay/test_table_body_pose.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_table_body_pose.luau")],cwd=ROOT,check=True)
(OUT/"test_visual_scale.luau").write_text((ROOT/"Tools/Gameplay/test_visual_scale.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_visual_scale.luau")],cwd=ROOT,check=True)

# Execute the actual curved rasterizer. Only engine image binding and clock are mocked.
text=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/CurvedPaintView.luau").read_text(encoding="utf-8")
start=text.index('local View =')
text="local R=require('@lune/roblox')\nlocal task=require('@lune/task')\nlocal Vector2,Vector3,Color3=R.Vector2,R.Vector3,R.Color3\nlocal B=require('./CurvedRasterBoundary')\nlocal AssetService,Content,workspace,os=B.AssetService,B.Content,B.workspace,B.os\nlocal Curve=require('./CurvedSurface')\nlocal Data=require('./BodySurfaceData')\nlocal Config=require('./GameConfig')\nlocal Types=require('./GameTypes')\nlocal TotemConfig=require('./RuneTotemConfig')\nlocal MaskData=require('./RuneTotemMaskData')\n"+text[start:]
(OUT/"CurvedPaintView.luau").write_text(text,encoding="utf-8")
for name in ("CurvedRasterBoundary","CurvedRasterReference","test_curved_raster"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_curved_raster.luau")],cwd=ROOT,check=True)
(OUT/"test_curved_raster_stream.luau").write_text((ROOT/"Tools/Gameplay/test_curved_raster_stream.luau").read_text(encoding="utf-8"),encoding="utf-8")
for fps in (30, 60):
    for pixels in (100, 300):
        # Isolate large stress fixtures so another case's retained memory does not skew timing.
        subprocess.run(["lune","run",str(OUT/"test_curved_raster_stream.luau"),str(fps),str(pixels)],cwd=ROOT,check=True)

brush_source = (ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/PaintBrush3DView.luau").read_text(encoding="utf-8")
brush_prefix = """local R = require('@lune/roblox')
local Vector2, Vector3, CFrame, Color3, UDim, UDim2, Enum, Instance = R.Vector2, R.Vector3, R.CFrame, R.Color3, R.UDim, R.UDim2, R.Enum, R.Instance
local ModelTemplates = { FindEffect = function() return nil end }
local folder = { IsA = function() return true end }
local workspace = { FindFirstChild = function() return folder end }
"""
(OUT/"PaintBrush3DView.luau").write_text(brush_prefix + brush_source[brush_source.index("local PaintBrush3DView ="):], encoding="utf-8")
(OUT/"test_brush_contact.luau").write_text((ROOT/"Tools/Gameplay/test_brush_contact.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_brush_contact.luau")],cwd=ROOT,check=True)

# Exercise production client lifecycle methods with input/camera/network boundaries.
(OUT/"LifecycleTool.luau").write_text("local task=require('@lune/task')\n"+(shared/"LifecycleTool.luau").read_text(encoding="utf-8"),encoding="utf-8")
paint_ctrl_src=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/Processing/ClientPaintController.luau").read_text(encoding="utf-8")
paint_ctrl_prefix=(
    "local ProfileRules=require('./PlayerProfileRules')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local R=require('@lune/roblox')\n"
    "local Vector2,Vector3,Enum,CFrame=R.Vector2,R.Vector3,R.Enum,R.CFrame\n"
    "local B=require('./PaintClientBoundary')\n"
    "local Players,workspace,os,UserInputService={LocalPlayer=B.player,GetPlayerByUserId=function() return nil end},B.workspace,B.os,B.UserInputService\n"
    "local GuiService={GetGuiInset=function() return Vector2.zero end}\n"
    "local RaycastParams={new=function() return {} end}\n"
    "local Config=require('./GameConfig')\n"
    "local Types=require('./GameTypes')\n"
    "local GameTexts={}\n"
    "local Sound=B.Sound\n"
    "local Rotation=require('./PaintRotation')\n"
    "local Surface=require('./PaintSurface')\n"
    "local Curve=require('./CurvedSurface')\n"
    "local MaskData=require('./RuneTotemMaskData')\n"
    "local TotemConfig=require('./RuneTotemConfig')\n"
    "local Net=require('./VisualNet')\n"
    "local Lifecycle=require('./LifecycleTool')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local PaintBrush=require('./PaintBrushContact')\n"
    "local PaintEffects2D={Canvas=function() return nil end,Prewarm=function() end,EmitStrokeSpark=function() end,EmitFlowMote=function() end,PlayRegionBurst=function() end,BurstAt=function() end,UpdateRangeRing=function() end,HideRangeRing=function() end,Destroy=function() end}\n"
    "PaintBrush.Resolver=function() return B.resolve end\n"
    "local ClientPreloadManager={Promote=function() end}\n"
    "local UIManager={SetExternalMouseUnlock=function() end}\n"
)
(OUT/"ClientPaintController.luau").write_text(paint_ctrl_prefix+paint_ctrl_src[paint_ctrl_src.index("export type Env ="):],encoding="utf-8")
hud_ctrl_src=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/Processing/ClientHudAndNoticeController.luau").read_text(encoding="utf-8")
hud_ctrl_prefix=(
    "local ProfileRules=require('./PlayerProfileRules')\nlocal Color3=require('@lune/roblox').Color3\n"
    "local R=require('@lune/roblox')\n"
    "local Vector2,Vector3,Enum,CFrame=R.Vector2,R.Vector3,R.Enum,R.CFrame\n"
    "local B=require('./PaintClientBoundary')\n"
    "local Players,workspace,os,UserInputService={LocalPlayer=B.player,GetPlayerByUserId=function() return nil end},B.workspace,B.os,B.UserInputService\n"
    "local NumberExtension=require('./NumberExtension')\n"
    "local Config=require('./GameConfig')\n"
    "local Types=require('./GameTypes')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Hints=require('./Hints')\n"
    "local WorldInteractionRules=require('./WorldInteractionRules')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local TotemConfig=require('./RuneTotemConfig')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Net=require('./VisualNet')\n"
    "local Sound=B.Sound\n"
    "local GameData=require('./GameData')\n"
    "local CarryStackHudView={NotifyOverload=function() end}\n"
    "local TweenService={Create=function() return {Play=function() end,Cancel=function() end,Completed={Connect=function() return {Disconnect=function() end} end}} end}\n"
    "local HitRules=require('./HitFeedbackRules')\n"
    "local Debris,ModelTemplates={AddItem=function() end},{FindEffectInstance=function() return nil end}\n"
    "local UIManager={GetTargetGuiManager=function() return {Refresh=function() end,RefreshHits=function() end} end,HasShowingWindow=function() return false end,FitTextWithShadow=function() end,ShowFloatingToast=function() end}\n"
)
(OUT/"ClientHudAndNoticeController.luau").write_text(hud_ctrl_prefix+hud_ctrl_src[hud_ctrl_src.index("export type Callbacks ="):],encoding="utf-8")
source=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/ClientProcessingManager.luau").read_text(encoding="utf-8")
methods=[
    source[source.index("function Client.Text("):source.index("local function AutomationHost(")],
    source[source.index("PaintCallbacks = function("):source.index("\nreturn Client")],
]
prefix=(
    "local R=require('@lune/roblox')\n"
    "local debug={profilebegin=function()end,profileend=function()end}\n"
    "local Vector2,Vector3,Enum,CFrame=R.Vector2,R.Vector3,R.Enum,R.CFrame\n"
    "local B=require('./PaintClientBoundary')\n"
    "local player,workspace,os,UserInputService=B.player,B.workspace,B.os,B.UserInputService\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BruteRules=require('./BruteUpgradeRules')\n"
    "local NumberExtension=require('./NumberExtension')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Hints=require('./Hints')\n"
    "local WorldInteractionRules=require('./WorldInteractionRules')\n"
    "local HitRules=require('./HitFeedbackRules')\n"
    "local MeleeHitbox=require('./MeleeHitbox')\n"
    "local Net=require('./VisualNet')\n"
    "local Rotation=require('./PaintRotation')\n"
    "local TotemConfig=require('./RuneTotemConfig')\n"
    "local TablePose=function() return CFrame.identity end\n"
    "local tableModel=nil\n"
    "local tablePlacement={Position=Vector3.zero}\n"
    "local furnaceMouth={WorldPosition=Vector3.zero}\n"
    "local GuiService={GetGuiInset=function() return Vector2.zero end}\n"
    "local PaintCamera={}\n"
    "local positions={Pool=Vector3.new(100,0,0),Table=Vector3.new(100,0,0),Altar=Vector3.new(100,0,0),Shelf=Vector3.new(100,0,0),Sigil=Vector3.new(100,0,0)}\n"
    "local Sound=B.Sound\n"
    "local UIManager={GetTargetGuiManager=function() return {Refresh=function() end,RefreshHits=function() end} end,HasShowingWindow=function() return false end}\n"
    "local ClientAutomationController={SyncMachineWorking=function() end}\n"
    "local ClientCombatController={IsCombatInputAllowed=function() return true end,CancelHitFeedback=function() end,HitFeedback=function() end,Attack=function() end,SetAttackHeld=function() end,UpdateMelee=function() end,OnHit=function() end,HandleAttackResult=function() end,HandleSwing=function() end}\n"
    "local ClientPaintController=require('./ClientPaintController')\n"
    "local ClientHudAndNoticeController=require('./ClientHudAndNoticeController')\n"
    "local function IsCutsceneActive() return false end\n"
    "local paintEnv={tableModel=tableModel,tablePlacement=tablePlacement,furnaceMouth=furnaceMouth,tablePose=TablePose}\n"
    "local function AsPaintState(self) return self end\n"
    "local function AsCombatState(self) return self end\n"
    "local function AsHudState(self) return self end\n"
    "local PaintCallbacks\n"
    "local CombatCallbacks\n"
    "local HudCallbacks\n"
    "local Client={}\n"
    "Client.__index=Client\n"
)
(OUT/"PaintClientLifecycle.luau").write_text(prefix+"\n".join(methods)+"\nreturn Client\n",encoding="utf-8")
for name in ("PaintClientBoundary","test_paint_client_lifecycle"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_paint_client_lifecycle.luau")],cwd=ROOT,check=True)

# Restore framework behavior under offline service boundaries; production methods are retained.
lobby_rules_src = (shared / "LobbyTeamRules.luau").read_text(encoding="utf-8")
(OUT / "LobbyTeamRules.luau").write_text(lobby_rules_src.replace("require(script.Parent.GameConfig)", "require('./GameConfig')"), encoding="utf-8")
for name in ("FoundationBoundary", "test_foundation"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
def foundation_module(name, source_path, marker, prefix):
    source=(ROOT/source_path).read_text(encoding="utf-8")
    (OUT/(name+".luau")).write_text(prefix+source[source.index(marker):],encoding="utf-8")
foundation_module("FoundationProtocol", "Scripts-Game/ReplicatedStorage/Scripts/Shared/FoundationNet.luau", "local Net =", "local requestEvent,notifyEvent={},{}\nlocal NetMsg={}\n")
foundation_module("ServerGameInfo", "Scripts-Game/ServerStorage/Scripts/ServerGameInfo.luau", "export type PlayerInfo", "local Config=require('./GameConfig')\nlocal B=require('./FoundationBoundary')\nlocal SaveRules=require('./SaveRules')\nlocal ProfileRules=require('./PlayerProfileRules')\nlocal Config=require('./GameConfig')\nlocal Net=B.Net\nlocal Store=require('./ServerPlayerSaveStore')\nlocal ServerMsg=B.ServerMsg\nlocal task=require('@lune/task')\n")
foundation_module("ClientGameInfo", "Scripts-Game/ReplicatedStorage/Scripts/Client/ClientGameInfo.luau", "local profile:", "local Config=require('./GameConfig')\nlocal SaveRules=require('./SaveRules')\nlocal ProfileRules=require('./PlayerProfileRules')\nlocal ClientMsg=require('./FoundationBoundary').ClientMsg\n")
foundation_module("ServerMarketplaceManager", "Scripts-Game/ServerStorage/Scripts/ServerGameManager/ServerMarketplaceManager.luau", "local Manager =", "local B=require('./FoundationBoundary')\nlocal Players,MarketplaceService,DataStoreService,MemoryStoreService,RunService,Enum=B.Players,B.MarketplaceService,B.DataStoreService,B.MemoryStoreService,B.RunService,B.Enum\nlocal task=require('@lune/task')\nlocal Config=require('./GameConfig')\nlocal Lifecycle=require('./LifecycleTool')\nlocal Net=B.Net\nlocal ProfileRules=require('./PlayerProfileRules')\nlocal SaveRules=require('./SaveRules')\nlocal Info=require('./ServerGameInfo')\nlocal Analytics=B.Analytics\n")
foundation_module("ServerPlayerSettingManager", "Scripts-Game/ServerStorage/Scripts/ServerGameManager/ServerPlayerSettingManager.luau", "local Manager =", "local Net=require('./FoundationBoundary').Net\nlocal Config=require('./GameConfig')\nlocal Lifecycle=require('./LifecycleTool')\nlocal Info=require('./ServerGameInfo')\n")
foundation_module("ServerGameSceneManager", "Scripts-Game/ServerStorage/Scripts/ServerGameSceneManager.luau", "export type ServerSceneHost", "local B=require('./FoundationBoundary')\nlocal Players,RunService,workspace=B.Players,B.RunService,B.workspace\nlocal Lifecycle=require('./LifecycleTool')\nlocal Config=require('./GameConfig')\nlocal NetMsg,LobbyTeamRules=B.Net,require('./LobbyTeamRules')\nlocal OpeningNet={IsAvailable=function() return false end,ConnectFinishOpening=function() return nil end}\nlocal TeleportTool={IsPlayerTeleporting=function() return false end,SafeTeleport=function() return true end}\nlocal Info=require('./ServerGameInfo')\nlocal Processing=B.Processing\nlocal QuickCommand={new=function() return {Init=function()end,AddPlayer=function()end,Destroy=function()end} end}\nlocal OpeningGuard={Begin=function()end,Finish=function()end}\n")
foundation_module("ServerGameManager", "Scripts-Game/ServerStorage/Scripts/ServerGameManager/init.luau", "export type ServerSceneHost", "local B=require('./FoundationBoundary')\nlocal Players,RunService,DataStoreService,game,workspace=B.Players,B.RunService,B.DataStoreService,B.game,B.workspace\nlocal task=require('@lune/task')\nlocal Lifecycle=require('./LifecycleTool')\nlocal Config=require('./GameConfig')\nlocal Net=B.Net\nlocal GMConfig={IsGMPlayer=function() return false end}\nlocal Info=require('./ServerGameInfo')\nlocal Store=require('./ServerPlayerSaveStore')\nlocal Analytics,Chat=B.Analytics,B.Chat\nlocal Settings=require('./ServerPlayerSettingManager')\nlocal Marketplace=require('./ServerMarketplaceManager')\nlocal PermanentLoadout=B.PermanentLoadout\nlocal Context=B.Context\nlocal script={Parent={FindFirstChild=function(_,name) if name=='ServerGameSceneManager' then return 'ServerGameSceneManager' end return nil end}}\nlocal function requireDynamic(mod) if mod=='ServerGameSceneManager' then return require('./ServerGameSceneManager') end return nil end\n")
foundation_module("ClientGameSceneManager", "Scripts-Game/ReplicatedStorage/Scripts/Client/ClientGameSceneManager.luau", "local Manager =", "local B=require('./FoundationBoundary')\nlocal Players,RunService,workspace=B.Players,B.RunService,B.workspace\nlocal TranslationTool={CustomAutoLocalizeTextLabel=function() end}\nlocal Net,Config,UIManager,Processing=B.Net,require('./GameConfig'),B.UI,B.ClientProcessing\nlocal OpeningNet={FireFinishOpening=function() return false end}\nlocal GameTexts=require('./GameTexts')\nlocal Lifecycle=require('./LifecycleTool')\nlocal Toolbar=B.ClientToolbar\nlocal QuickCommandNet={ConnectNotify=function() return nil end}\nlocal QuickCommandView={new=function() return {SetEnabled=function()end,SetHealthLocked=function()end,ShowFeedback=function()end,Destroy=function()end} end}\nlocal PlayerHealthBarView={new=function() return {Update=function()end,Destroy=function()end} end}\nlocal PassiveBuffHudView={new=function() return {Init=function()end,SetSuppressed=function()end,Destroy=function()end} end}\nlocal PermanentDisplayStandController={new=function() return {Init=function()end,Destroy=function()end} end}\nlocal SettlementWindow={new=function() return {Destroy=function()end} end}\nlocal Info=require('./ClientGameInfo')\nlocal ClientMsg=B.ClientMsg\nlocal PermanentShopWindow={new=function() return {Destroy=function()end} end}\n")
foundation_module("ClientGameManager", "Scripts-Game/ReplicatedStorage/Scripts/Client/ClientGameManager.luau", "export type ClientSceneManager", "local B=require('./FoundationBoundary')\nlocal Players=B.Players\nlocal StarterGui,MarketplaceService,Enum=B.StarterGui,B.MarketplaceService,B.Enum\nlocal Config=require('./GameConfig')\nlocal RunService,Net,Sound,UIManager=B.RunService,B.Net,B.Sound,B.UI\nlocal Lifecycle=require('./LifecycleTool')\nlocal SaveRules=require('./SaveRules')\nlocal Info=require('./ClientGameInfo')\nlocal script={Parent={FindFirstChild=function(_,name) if name=='ClientGameSceneManager' then return 'ClientGameSceneManager' end return nil end}}\nlocal function requireDynamic(mod) if mod=='ClientGameSceneManager' then return require('./ClientGameSceneManager') end return nil end\n")
foundation_module("PlayerSaveInfoVersionUpdateTool", "Scripts-Game/ServerStorage/Scripts/PlayerSaveInfoVersionUpdateTool/init.luau", "local Tool =", "local Config=require('./GameConfig')\nlocal Rules=require('./SaveRules')\n")
# ServerGameSceneManager & ClientGameSceneManager 需在 Lune 测试中替换 LoadModule 与 IsA
for mod_name in ("ServerGameManager", "ClientGameManager"):
    p = OUT / (mod_name + ".luau")
    txt = p.read_text(encoding="utf-8")
    txt = txt.replace("local LoadModule: (ModuleScript) -> any = require :: any", "local LoadModule = requireDynamic")
    txt = txt.replace("and lobbyScene:IsA(\"ModuleScript\")", "")
    txt = txt.replace("and gameScene:IsA(\"ModuleScript\")", "")
    txt = txt.replace("and fallbackGame:IsA(\"ModuleScript\")", "")
    txt = txt.replace("and fallbackLobby:IsA(\"ModuleScript\")", "")
    p.write_text(txt, encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_foundation.luau")],cwd=ROOT,check=True)

foundation_module("GuiWrapperBase", "Scripts-Game/ReplicatedStorage/Scripts/Client/UIManager/GuiWrapperBase.luau", "local GuiWrapperBase =", "local LifecycleTool=require('./LifecycleTool')\n")
foundation_module("GameFrameWrapper", "Scripts-Game/ReplicatedStorage/Scripts/Client/UIManager/GameFrameWrapper.luau", "local Wrapper =", "local U=require('./FoundationUIBoundary')\nlocal workspace=U.workspace\nlocal GuiWrapperBase=require('./GuiWrapperBase')\nlocal Lifecycle=require('./LifecycleTool')\n")
for name in ("FoundationUIBoundary", "test_foundation_ui"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
foundation_module("ProcessingTextTool", "Scripts-Game/ReplicatedStorage/Scripts/Client/ProcessingTextTool.luau", "local Tool =", "local U=require('./FoundationUIBoundary')\nlocal GameTexts=require('./GameTexts')\nlocal TranslationTool,TextFitting=U.TranslationTool,U.TextFitting\n")
for name in ("GameScreenGuiManager", "TargetGuiManager", "ScreenLayoutGuideFrameManager"):
    foundation_module(name, "Scripts-Game/ReplicatedStorage/Scripts/Client/UIManager/"+name+".luau", "local Manager =", "local R=require('@lune/roblox')\nlocal UDim2,Vector2,Color3,Enum=R.UDim2,R.Vector2,R.Color3,R.Enum\nlocal U=require('./FoundationUIBoundary')\nlocal Players,ReplicatedStorage,workspace,UserInputService,GuiService=U.Players,{UI=U.templates},U.workspace,U.UserInputService,U.GuiService\nlocal TweenService,TweenInfo=U.TweenService,U.TweenInfo\nlocal GameTexts=require('./GameTexts')\nlocal ProcessingText=require('./ProcessingTextTool')\nlocal Lifecycle=require('./LifecycleTool')\nlocal NumberExtension=require('./NumberExtension')\nlocal Config=require('./GameConfig')\nlocal PaintPointer=U.PaintPointer\n")
source=(ROOT/"Scripts-Game/ReplicatedStorage/Scripts/Client/UIManager/init.luau").read_text(encoding="utf-8")
start=source.index("local ModalTransparency:")
prefix="local U=require('./FoundationUIBoundary')\nlocal UIManager={}\nlocal LifecycleTool=require('./LifecycleTool')\nlocal scope=LifecycleTool.new()\nlocal initialized=false\nlocal buttonEffects={}\nlocal uiTemplatesFolder=U.templates\nlocal ClientMsg,TextFitting,GameSoundTool=U.ClientMsg,U.TextFitting,U.Sound\nlocal tweenService,workspace,Enum,TweenInfo=U.TweenService,U.workspace,U.Enum,U.TweenInfo\nlocal userInputService=U.UserInputService\nlocal guiService=U.GuiService\nlocal Vector2=require('@lune/roblox').Vector2\nlocal windowOrder={}\nlocal viewportScope=nil\nlocal ownedGui=nil\nlocal hudWrapper=nil\nlocal Players=U.Players\nlocal GameFrameWrapper=require('./GameFrameWrapper')\n"
prefix+="local screenManager=require('./GameScreenGuiManager').new()\nlocal targetManager=require('./TargetGuiManager').new()\nlocal faceManager=require('./PaintFaceGuiManager').new()\nlocal cellManager=require('./PaintCellFrameManager').new()\nlocal guideManager=require('./ScreenLayoutGuideFrameManager').new()\n"
(OUT/"UIManager.luau").write_text(prefix+source[start:],encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_foundation_ui.luau")],cwd=ROOT,check=True)
(OUT/"test_ui_template_managers.luau").write_text((ROOT/"Tools/Gameplay/test_ui_template_managers.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_ui_template_managers.luau")],cwd=ROOT,check=True)
foundation_module("TouchJumpController", "Scripts-Game/ReplicatedStorage/Scripts/Client/TouchJumpController.luau", "local Controller =", "local R=require('@lune/roblox')\nlocal UDim2,Enum=R.UDim2,R.Enum\nlocal U=require('./FoundationUIBoundary')\nlocal Players,GuiService,RunService,UserInputService=U.Players,U.GuiService,U.RunService,U.UserInputService\nlocal Lifecycle=require('./LifecycleTool')\n")
(OUT/"test_touch_jump.luau").write_text((ROOT/"Tools/Gameplay/test_touch_jump.luau").read_text(encoding="utf-8"),encoding="utf-8")
subprocess.run(["lune","run",str(OUT/"test_touch_jump.luau")],cwd=ROOT,check=True)


# Execute named wire and compatibility adapter against shared remote signals.
for name in ("FoundationWireBoundary", "test_foundation_wire"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
foundation_module("FoundationWire", "Scripts-Game/ReplicatedStorage/Scripts/Shared/NetMsg.luau", "local Net =", "local W=require('./FoundationWireBoundary')\nlocal folder=W.folder\nlocal Config=require('./GameConfig')\nlocal LobbyRules=require('./LobbyTeamRules')\n")
foundation_module("FoundationAdapter", "Scripts-Game/ReplicatedStorage/Scripts/Shared/FoundationNet.luau", "local Net =", "local NetMsg=require('./FoundationWire')\n")
foundation_module("PlayerContextTool", "Scripts-Game/ServerStorage/Scripts/PlayerContextTool.luau", "local Tool =", "local Config=require('./GameConfig')\nlocal LocalizationService={GetCountryRegionForPlayerAsync=function()error('test unavailable region')end}\nlocal ConfigService={}\n")
subprocess.run(["lune","run",str(OUT/"test_foundation_wire.luau")],cwd=ROOT,check=True)
subprocess.run(["python",str(ROOT/"Tools/Gameplay/check_foundation_contracts.py")],cwd=ROOT,check=True)

subprocess.run(["lune","run",str(ROOT/"Tools/Gameplay/test_foundation_assets.luau")],cwd=ROOT,check=True)

# Execute actual analytics queue and deadline code with memory HTTP and deterministic clocks.
for name in ("AnalyticsBoundary", "test_analytics"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
foundation_module("AnalyticsTool", "Scripts-Game/ServerStorage/Scripts/AnalyticsTool.luau", "local Analytics =", "local A=require('./AnalyticsBoundary')\nlocal HttpService,RunService,Config,Info,GameAnalytics,ServerConfig=A.HttpService,A.RunService,A.Config,A.Info,A.GameAnalytics,A.ServerConfig\nlocal Lifecycle=require('./LifecycleTool')\nlocal os,task,warn=A.os,A.task,A.warn\n")
subprocess.run(["lune","run",str(OUT/"test_analytics.luau")],cwd=ROOT,check=True)

for name in ("ChatBoundary", "test_foundation_chat"):
    (OUT/(name+".luau")).write_text((ROOT/"Tools/Gameplay"/(name+".luau")).read_text(encoding="utf-8"),encoding="utf-8")
foundation_module("QuickCommandService", "Scripts-Game/ServerStorage/Scripts/QuickCommandService.luau", "export type CommandHandler", "local C=require('./ChatBoundary')\nlocal Players,RunService,Config,GMConfig,Info,game,QuickCommandNet=C.Players,C.RunService,C.Config,C.GMConfig,C.Info,C.game,C.QuickCommandNet\nlocal Lifecycle=require('./LifecycleTool')\n")
foundation_module("ServerPlayerChatCommandManager", "Scripts-Game/ServerStorage/Scripts/ServerGameManager/ServerPlayerChatCommandManager.luau", "local Manager =", "local C=require('./ChatBoundary')\nlocal Players,RunService,TextChatService,TeleportService,Config,GMConfig,Instance,Info,game=C.Players,C.RunService,C.TextChatService,C.TeleportService,C.Config,C.GMConfig,C.Instance,C.Info,C.game\nlocal Lifecycle=require('./LifecycleTool')\nlocal QuickCommandService=require('./QuickCommandService')\n")
monster_core_source = (server / "Horror" / "MonsterCore.luau").read_text(encoding="utf-8")
protected_hit = monster_core_source.split("local function ApplyProtectedPlayerHit", 1)[1].split("local function ResolveActiveAttackHits", 1)[0]
locked_health_minimum = re.search(r"local LOCKED_HEALTH_MINIMUM = \d+", monster_core_source).group()
(OUT / "ProtectedPlayerHit.luau").write_text(
    f"{locked_health_minimum}\nlocal function ApplyProtectedPlayerHit{protected_hit}return ApplyProtectedPlayerHit\n",
    encoding="utf-8",
)
subprocess.run(["lune","run",str(OUT/"test_foundation_chat.luau")],cwd=ROOT,check=True)


run_hit_feedback_tests()

geometry_source = (shared / "CageGeometry.luau").read_text(encoding="utf-8")
(OUT / "CageGeometry.luau").write_text(
    "local R=require('@lune/roblox')\nlocal CFrame,Vector3=R.CFrame,R.Vector3\nlocal Physics=require('./PhysicsConfig')\n"
    + geometry_source[geometry_source.index("local Geometry ="):],
    encoding="utf-8",
)

# Exercise station prompt distances, toolbar potion isolation, respawn rescue, and looped audio with production modules.
for name in ("StationPotionBoundary", "test_station_and_potions"):
    (OUT / (name + ".luau")).write_text((ROOT / "Tools/Gameplay" / (name + ".luau")).read_text(encoding="utf-8"), encoding="utf-8")

zone_src = (server / "StreetWalkZones.luau").read_text(encoding="utf-8")
(OUT / "StreetWalkZones.luau").write_text("local Vector3=require('@lune/roblox').Vector3\n" + zone_src, encoding="utf-8")
for test_name in ("test_street_walk_zones", "test_npc_street_motion", "test_npc_crowd_ai"):
    subprocess.run(["lune", "run", f"Tools/Gameplay/{test_name}.luau"], cwd=ROOT, check=True)
scene_src = (server / "Scene.luau").read_text(encoding="utf-8")
scene_body = scene_src[scene_src.index("local Scene = {}"):].replace(":WaitForChild(", ":FindFirstChild(")
scene_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Instance,Vector3,CFrame,Enum=R.Instance,R.Vector3,R.CFrame,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,RaycastParams,PhysicsService=B.workspace,B.RaycastParams,B.PhysicsService\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Config=require('./GameConfig')\n"
    "local ThrowArc=require('./ThrowArc')\n"
    "local PaintRotation=require('./PaintRotation')\n"
    "local BodyPlacementMarkers=require('./BodyPlacementMarkers')\n"
    "local FixedCamera=require('./StationFixedCamera')\n"
    "local CageGeometry=require('./CageGeometry')\n"
    "local StreetZones=require('./StreetWalkZones')\n"
)
fixed_cam_src = (shared / "FixedCamera.luau").read_text(encoding="utf-8")
fixed_cam_body = fixed_cam_src[fixed_cam_src.index("export type MarkerSettings ="):]
station_cam_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Instance,Vector3,CFrame,Color3,Enum=R.Instance,R.Vector3,R.CFrame,R.Color3,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local Players,Workspace=B.Players,B.workspace\n"
    "local TweenService={Create=function() return {Play=function() end,Cancel=function() end,Destroy=function() end,Completed={Connect=function() return {Disconnect=function() end} end}} end}\n"
)
(OUT / "StationFixedCamera.luau").write_text(station_cam_prefix + fixed_cam_body, encoding="utf-8")
(OUT / "StationScene.luau").write_text(scene_prefix + scene_body, encoding="utf-8")
(OUT / "StationSceneFallback.luau").write_text(scene_prefix + scene_body, encoding="utf-8")

rep_src = (server / "Replication.luau").read_text(encoding="utf-8")
(OUT / "StationReplication.luau").write_text(
    "local Types=require('./GameTypes')\nlocal Net=require('./StationPotionBoundary').Net\n" + rep_src[rep_src.index("local Replication ="):],
    encoding="utf-8",
)

write_model_templates("StationModelTemplates.luau", "require('./StationPotionBoundary').ReplicatedStorage")
mover_src = (server / "KinematicMover.luau").read_text(encoding="utf-8")
mover_body = mover_src[mover_src.index("local KinematicMover = {}"):]
mover_body = mover_body.replace("self.root:IsDescendantOf(workspace)", "self.root:IsDescendantOf(B.district)")
mover_body = re.sub(r"\b([A-Za-z_][\w.]*):PivotTo\(", r"B.PivotTo(\1, ", mover_body)
mover_body = mover_body.replace(
    "\tself.targetPose = targetPose\n\tself.alignPos.Position = targetPose.Position\n\tself.alignOri.CFrame = targetPose.Rotation",
    "\tself.targetPose = targetPose\n\tself.alignPos.Position = targetPose.Position\n\tself.alignOri.CFrame = targetPose.Rotation\n\tB.PivotTo(self.model, targetPose)",
)
mover_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Instance,Enum=R.CFrame,R.Vector3,R.Instance,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace=B.workspace\n"
)
(OUT / "KinematicMover.luau").write_text(mover_prefix + mover_body, encoding="utf-8")
agents_src = (server / "AutomationAgents.luau").read_text(encoding="utf-8")
agents_body = agents_src[agents_src.index("local AutomationAgents = {}"):]
agents_body = re.sub(r"\b([A-Za-z_][\w.]*):PivotTo\(", r"B.PivotTo(\1, ", agents_body)
agents_body = re.sub(r"([A-Za-z_][\w.]*):GetPivot\(\)", r"\1.WorldPivot", agents_body)
agents_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Color3,Instance,Enum=R.CFrame,R.Vector3,R.Color3,R.Instance,R.Enum\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Types=require('./GameTypes')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BruteRules=require('./BruteUpgradeRules')\n"
    "local BulletPassiveRules=require('./BulletPassiveRules')\n"
    "local MeleeHitbox=require('./MeleeHitbox')\n"
    "local CarryLayoutRules=require('./CarryLayoutRules')\n"
    "local Lifecycle=require('./LifecycleTool')\n"
    "local ModelTemplates=require('./StationModelTemplates')\n"
    "local B=require('./StationPotionBoundary')\n"
    "local Players,ReplicatedStorage,workspace,RaycastParams=B.Players,B.ReplicatedStorage,B.workspace,B.RaycastParams\n"
    "local Net,NPC,Carry,Ragdoll,Scene=B.Net,B.NPC,B.Carry,B.Ragdoll,require('./StationScene')\n"
    "local KinematicMover=require('./KinematicMover')\n"
)
(OUT / "AutomationAgents.luau").write_text(agents_prefix + agents_body, encoding="utf-8")

movement_text = (server / "PersonalMovement.luau").read_text(encoding="utf-8")
(OUT / "PersonalMovement.luau").write_text(
    "local Vector3=require('@lune/roblox').Vector3\nlocal Config=require('./GameConfig')\nlocal Rules=require('./PersonalUpgradeRules')\n"
    + movement_text[movement_text.index("local Movement ="):],
    encoding="utf-8",
)
rules_src = (shared / "CageStackRules.luau").read_text(encoding="utf-8")
(OUT / "CageStackRules.luau").write_text(
    "local R=require('@lune/roblox')\nlocal Vector3,CFrame=R.Vector3,R.CFrame\n"
    "local Physics=require('./PhysicsConfig')\nlocal CageGeometry=require('./CageGeometry')\n"
    + rules_src[rules_src.index("local Rules = {}"):],
    encoding="utf-8",
)
cage_src = (server / "Processing/StorageCageController.luau").read_text(encoding="utf-8")
cage_body = cage_src[cage_src.index("export type Context ="):]
cage_body = cage_body.replace("model:PivotTo(", "B.PivotTo(model, ")
cage_body = re.sub(r"([A-Za-z_][\w.]*):GetPivot\(\)", r"\1.WorldPivot", cage_body)
cage_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Instance,Enum=R.CFrame,R.Vector3,R.Instance,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,Random=B.workspace,{new=function() return B.Random end}\n"
    "local Config=require('./GameConfig')\n"
    "local Types=require('./GameTypes')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local CageStackRules=require('./CageStackRules')\n"
    "local AutoRunePattern=require('./AutoRunePattern')\n"
    "local RuneTotemConfig=require('./RuneTotemConfig')\n"
    "local Scene=require('./StationScene')\n"
    "local NPC,Carry,Ragdoll=B.NPC,B.Carry,B.Ragdoll\n"
)
(OUT / "StorageCageController.luau").write_text(cage_prefix + cage_body, encoding="utf-8")
auto_src = (server / "Processing/AutomationController.luau").read_text(encoding="utf-8")
auto_body = auto_src[auto_src.index("export type PlayerCoinData ="):]
auto_body = auto_body.replace("model:PivotTo(", "B.PivotTo(model, ")
auto_body = re.sub(r"([A-Za-z_][\w.]*):GetPivot\(\)", r"\1.WorldPivot", auto_body)
auto_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Color3,Instance,Enum=R.CFrame,R.Vector3,R.Color3,R.Instance,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,HttpService=B.workspace,B.HttpService\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local Types=require('./GameTypes')\n"
    "local Net=B.Net\n"
    "local Lifecycle=require('./LifecycleTool')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local VisualRules=require('./VisualRules')\n"
    "local AutomationRules=require('./AutomationRules')\n"
    "local AutoRunePattern=require('./AutoRunePattern')\n"
    "local RuneTotemConfig=require('./RuneTotemConfig')\n"
    "local BruteRules=require('./BruteUpgradeRules')\n"
    "local Info,Scene,NPC,Carry=B.Info,require('./StationScene'),B.NPC,B.Carry\n"
    "local AutomationAgents=require('./AutomationAgents')\n"
)
(OUT / "AutomationController.luau").write_text(auto_prefix + auto_body, encoding="utf-8")
paint_sess_src = (server / "Processing/PaintSessionController.luau").read_text(encoding="utf-8")
paint_sess_body = paint_sess_src[paint_sess_src.index("export type Context ="):]
paint_sess_body = re.sub(r"\b([A-Za-z_]\w*):EquipTool\(", r"B.EquipTool(\1, ", paint_sess_body)
paint_sess_body = re.sub(r"\b([A-Za-z_]\w*):UnequipTools\(\)", r"B.UnequipTools(\1)", paint_sess_body)
paint_sess_body = re.sub(r"([A-Za-z_][\w.]*):GetPivot\(\)", r"\1.WorldPivot", paint_sess_body)
paint_sess_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Enum=R.CFrame,R.Vector3,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,HttpService,Players,Random=B.workspace,B.HttpService,B.Players,{new=function() return B.Random end}\n"
    "local Config=require('./GameConfig')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Types=require('./GameTypes')\n"
    "local Net=B.Net\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local VisualRules=require('./VisualRules')\n"
    "local Surface=require('./PaintSurface')\n"
    "local BodyPose=require('./PaintBodyPose')\n"
    "local PaintRotation=setmetatable({Create=function() return {center=Vector3.zero,radius=1} end},{__index=require('./PaintRotation')})\n"
    "local CurvedSurface=require('./CurvedSurface')\n"
    "local RuneTotemConfig=require('./RuneTotemConfig')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BodyPlacementMarkers=require('./BodyPlacementMarkers')\n"
    "local Scene,Carry,Painting,PersonalMovement=require('./StationScene'),B.Carry,require('./Painting'),require('./PersonalMovement')\n"
)
(OUT / "PaintSessionController.luau").write_text(paint_sess_prefix + paint_sess_body, encoding="utf-8")
econ_src = (server / "Processing/PotionEconomyController.luau").read_text(encoding="utf-8")
econ_body = econ_src[econ_src.index("export type PlayerEconomyData ="):]
econ_body = re.sub(r"\b([A-Za-z_]\w*):EquipTool\(", r"B.EquipTool(\1, ", econ_body)
econ_body = re.sub(r"([A-Za-z_][\w.]*):PivotTo\(", r"B.PivotTo(\1, ", econ_body)
econ_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Instance,Enum=R.CFrame,R.Vector3,R.Instance,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,HttpService,Players=B.workspace,B.HttpService,B.Players\n"
    "local NumberExtension=require('./NumberExtension')\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Types=require('./GameTypes')\n"
    "local Net=B.Net\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BruteRules=require('./BruteUpgradeRules')\n"
    "local ModelTemplates=require('./StationModelTemplates')\n"
)
(OUT / "PotionEconomyController.luau").write_text(econ_prefix + econ_body, encoding="utf-8")
carry_src = (server / "Processing/CarryThrowController.luau").read_text(encoding="utf-8")
carry_body = carry_src[carry_src.index("export type DepositBatch ="):]
carry_body = carry_body.replace("model:PivotTo(", "B.PivotTo(model, ")
carry_body = re.sub(r"([A-Za-z_][\w.]*):GetPivot\(\)", r"\1.WorldPivot", carry_body)
carry_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Instance,Enum=R.CFrame,R.Vector3,R.Instance,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,HttpService,RaycastParams,Random=B.workspace,B.HttpService,B.RaycastParams,{new=function() return B.Random end}\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Types=require('./GameTypes')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Surface=require('./PaintSurface')\n"
    "local ThrowArc=require('./ThrowArc')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local ModelTemplates=require('./StationModelTemplates')\n"
    "local BodyPlacementMarkers=require('./BodyPlacementMarkers')\n"
    "local Scene,Carry,NPC,Ragdoll,Ground=require('./StationScene'),B.Carry,B.NPC,B.Ragdoll,B.Ground\n"
    "local Players,Net={GetPlayers=function() return {} end},{Broadcast=function() end}\n"
)
(OUT / "CarryThrowController.luau").write_text(carry_prefix + carry_body, encoding="utf-8")
pm_src = (server / "ProcessingManager.luau").read_text(encoding="utf-8")
pm_body = pm_src[pm_src.index("type PlayerData ="):]
pm_body = re.sub(r"\b([A-Za-z_]\w*):WaitForChild\(", r"B.WaitForChild(\1, ", pm_body)
pm_body = re.sub(r"\b([A-Za-z_]\w*):EquipTool\(", r"B.EquipTool(\1, ", pm_body)
pm_body = re.sub(r"\b([A-Za-z_]\w*):UnequipTools\(\)", r"B.UnequipTools(\1)", pm_body)
pm_body = re.sub(r"\b([A-Za-z_]\w*)\.(CharacterRemoving|CharacterAdded|Died|Unequipped|Touched):Connect\(", r'B.Signal(\1, "\2"):Connect(', pm_body)
pm_body = pm_body.replace("wall:GetClosestPointOnSurface(other.Position)", "other.Position")
pm_body = pm_body.replace("self.runtime.Parent = workspace", "self.runtime.Parent = B.district")
pm_body = pm_body.replace("item.model:IsDescendantOf(workspace)", "item.model:IsDescendantOf(B.district)")
# Lune instances lack Destroying. Keep scope ownership for runtime teardown.
pm_body = pm_body.replace("self.scope:Own(self.runtime)", "self.scope.instances[self.runtime] = true")
pm_body = pm_body.replace("slash:Stop()", "B.StopSound(slash)")
pm_body = pm_body.replace("model:PivotTo(", "B.PivotTo(model, ")
pm_body = re.sub(r"([A-Za-z_][\w.]*):GetPivot\(\)", r"\1.WorldPivot", pm_body)
zone_src = (server / "Horror/HorrorZoneService.luau").read_text(encoding="utf-8")
(OUT / "StationHorrorZoneService.luau").write_text(
    "local R=require('@lune/roblox')\nlocal Vector3,CFrame=R.Vector3,R.CFrame\n"
    "local workspace=require('./StationPotionBoundary').workspace\n"
    + zone_src[zone_src.index("local HorrorZoneService ="):],
    encoding="utf-8",
)
egg_src = (server / "Horror/CorpseEggEvent.luau").read_text(encoding="utf-8")
egg_body = egg_src[egg_src.index("local CorpseEggEvent ="):].replace("model:GetPivot()", "model.WorldPivot")
(OUT / "StationCorpseEggEvent.luau").write_text(
    "local R=require('@lune/roblox')\nlocal Vector3,CFrame,Instance=R.Vector3,R.CFrame,R.Instance\n"
    "local B=require('./StationPotionBoundary')\nlocal HttpService,Ragdoll=B.HttpService,B.Ragdoll\n"
    "local Config,Physics=require('./GameConfig'),require('./PhysicsConfig')\n"
    "local HorrorZoneService=require('./StationHorrorZoneService')\n"
    "local KinematicMover={Attach=function() return nil end}\nlocal HorrorNet={Broadcast=function() end}\n"
    + egg_body,
    encoding="utf-8",
)
pm_prefix = (
    "local R=require('@lune/roblox')\n"
    "local CFrame,Vector3,Instance,Enum=R.CFrame,R.Vector3,R.Instance,R.Enum\n"
    "local PhysicalProperties={new=function(...) return R.PhysicalProperties.new(...) end}\n"
    "local task=require('@lune/task')\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Painting=require('./Painting')\n"
    "local RealPaintRotation=require('./PaintRotation')\n"
    "local PaintRotation=setmetatable({Create=function() return {center=Vector3.zero,radius=1} end},{__index=RealPaintRotation})\n"
    "local CurvedSurface=require('./CurvedSurface')\n"
    "local BodyPose=require('./PaintBodyPose')\n"
    "local VisualRules=require('./VisualRules')\n"
    "local Surface=require('./PaintSurface')\n"
    "local ThrowArc=require('./ThrowArc')\n"
    "local CageGeometry=require('./CageGeometry')\n"
    "local CageStackRules=require('./CageStackRules')\n"
    "local AutomationRules=require('./AutomationRules')\n"
    "local AutoRunePattern=require('./AutoRunePattern')\n"
    "local RuneTotemConfig=require('./RuneTotemConfig')\n"
    "local AutomationAgents=require('./AutomationAgents')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BruteRules=require('./BruteUpgradeRules')\n"
    "local NumberExtension=require('./NumberExtension')\n"
    "local PersonalMovement=require('./PersonalMovement')\n"
    "local ServerGunCombat={new=function() return {BindWeaponTool=function() end,OnFireBullets=function() end,OnBulletHit=function() end,SetShootingState=function() end,OnPlayerRemoving=function() end} end}\n"
    "local HorrorManager={new=function() return {AddPlayer=function() end,RemovePlayer=function() end,OnCharacterAdded=function() end,OnPlayerDied=function() end,GetSpawnCFrame=function(_,_,d) return d end,IsPlayerDead=function() return false end,IsPlayerWallLocked=function() return false end,GetCombatTarget=function() return nil end,DamageCombatTarget=function() return false end,GetCombatTargetsInRadius=function() return {} end,ApplyMeleeHit=function() return false end,Step=function() end,Destroy=function() end} end}\n"
    "local ModelTemplates=require('./StationModelTemplates')\n"
    "local BodyPlacementMarkers=require('./BodyPlacementMarkers')\n"
    "local Lifecycle=require('./LifecycleTool')\n"
    "local B=require('./StationPotionBoundary')\n"
    "local HorrorZoneService=require('./StationHorrorZoneService')\n"
    "local RaycastParams=B.RaycastParams\n"
    "local Net,workspace,Scene=B.Net,B.workspace,require('./StationScene')\n"
    "local Players,ReplicatedStorage,HttpService,RunService=B.Players,B.ReplicatedStorage,B.HttpService,B.RunService\n"
    "local NPC,Carry,Ragdoll,Ground,Door,Info=B.NPC,B.Carry,B.Ragdoll,B.Ground,B.Door,B.Info\n"
    "local QuickCommandService=require('./QuickCommandService')\n"
    "local CollisionGroups={Init=function() end}\n"
    "local Replication=require('./StationReplication')\n"
    "local StorageCageController=require('./StorageCageController')\n"
    "local AutomationController=require('./AutomationController')\n"
    "local PaintSessionController=require('./PaintSessionController')\n"
    "local PotionEconomyController=require('./PotionEconomyController')\n"
    "local CarryThrowController=require('./CarryThrowController')\n"
    "local ServerMsg={ConnectPlayerPermanentDataChanged=function() return {Disconnect=function() end} end}\n"
    "local Random={new=function() return B.Random end}\n"
)
customer_src = (server / "Processing/CustomerController.luau").read_text(encoding="utf-8")
(OUT / "CustomerController.luau").write_text(
    "local Config=require('./GameConfig')\n"
    "local Random={new=function() return {NextInteger=function(_,a,b) return b end, NextNumber=function(_,a,b) return (a+b)/2 end} end}\n"
    + customer_src[customer_src.index("local CustomerController = {}"):], encoding="utf-8")
pm_prefix += "local ProfileRules=require('./PlayerProfileRules')\nlocal CustomerController=require('./CustomerController')\n"
(OUT / "StationProcessingManager.luau").write_text(pm_prefix + pm_body, encoding="utf-8")

sound_src = (shared / "GameSoundTool.luau").read_text(encoding="utf-8")
sound_body = sound_src[sound_src.index("local soundsPools:"):].replace("part.Parent = workspace", "part.Parent = B.soundRoot")
sound_body = re.sub(
    r"\b(player|character)\.(CharacterAdded|CharacterRemoving|ChildAdded|ChildRemoved):Connect\(",
    r'B.Signal(\1, "\2"):Connect(',
    sound_body,
)
sound_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Instance,CFrame,Vector3,Enum=R.Instance,R.CFrame,R.Vector3,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local ReplicatedStorage,SoundService,Players=B.ReplicatedStorage,B.SoundService,B.Players\n"
    "local Config=require('./GameConfig')\n"
    "local Lifecycle=require('./LifecycleTool')\n"
)
(OUT / "StationSoundTool.luau").write_text(sound_prefix + sound_body, encoding="utf-8")

hud_station_src = (client / "Processing/ClientHudAndNoticeController.luau").read_text(encoding="utf-8")
hud_station_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Vector2,Vector3,Enum,CFrame=R.Vector2,R.Vector3,R.Enum,R.CFrame\n"
    "local B=require('./StationPotionBoundary')\n"
    "local Players,workspace,os=B.Players,B.workspace,B.os\n"
    "local UserInputService={TouchEnabled=false}\n"
    "local NumberExtension=require('./NumberExtension')\n"
    "local Config=require('./GameConfig')\n"
    "local Types=require('./GameTypes')\n"
    "local GameTexts=require('./GameTexts')\n"
    "local Hints=require('./Hints')\n"
    "local WorldInteractionRules=require('./WorldInteractionRules')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local TotemConfig=require('./RuneTotemConfig')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Net=B.Net\n"
    "local Sound=B.SoundMock\n"
    "local HitRules=require('./HitFeedbackRules')\n"
    "local Debris,ModelTemplates={AddItem=function() end},{FindEffectInstance=function() return nil end}\n"
    "local UIManager={GetTargetGuiManager=function() return {Refresh=function() end,RefreshHits=function() end} end,HasShowingWindow=function() return false end}\n"
)
(OUT / "ClientHudAndNoticeController.luau").write_text(
    hud_station_prefix + hud_station_src[hud_station_src.index("export type Callbacks ="):],
    encoding="utf-8",
)
client_src = (client / "ClientProcessingManager.luau").read_text(encoding="utf-8")
client_parts = []
for cname in ("Carried", "Held", "ShoulderOccupied", "Potions", "Update", "PlayAltarOutput", "UpdateAltar"):
    cstart = client_src.index("function Client." + cname + "(")
    cend = client_src.find("\nfunction Client.", cstart + 1)
    client_parts.append(client_src[cstart:cend])
hud_cb_start = client_src.index("HudCallbacks = function(")
hud_cb_end = client_src.index("\nreturn Client", hud_cb_start)
client_parts.append(client_src[hud_cb_start:hud_cb_end])
furnace_source = (ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/AltarFurnaceView.luau").read_text(encoding="utf-8")
(OUT / "AltarFurnaceView.luau").write_text(
    "local R=require('@lune/roblox')\n"
    "local Instance,Color3,Vector3,CFrame,Enum=R.Instance,R.Color3,R.Vector3,R.CFrame,R.Enum\n"
    "local workspace=R.Instance.new('Folder')\n"
    "local Random={new=function() return {} end}\n"
    "local Config=require('./GameConfig')\n" + furnace_source[furnace_source.index("local View ="):],
    encoding="utf-8",
)
client_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Vector2,Vector3,Enum,CFrame=R.Vector2,R.Vector3,R.Enum,R.CFrame\n"
    "local B=require('./StationPotionBoundary')\n"
    "local Players,player,workspace,os=B.Players,B.Players.LocalPlayer,B.workspace,B.os\n"
    "local UserInputService={TouchEnabled=false}\n"
    "local Config=require('./GameConfig')\n"
    "local GameData=require('./GameData')\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Hints=require('./Hints')\n"
    "local PersonalRules=require('./PersonalUpgradeRules')\n"
    "local BruteRules=require('./BruteUpgradeRules')\n"
    "local NumberExtension=require('./NumberExtension')\n"
    "local Net=B.Net\n"
    "local Sound=B.SoundMock\n"
    "local positions={Pool=Vector3.new(-20,2,0),Table=Vector3.new(0,2,0),Altar=Vector3.new(20,2,0),Shelf=Vector3.new(40,2,0),Sigil=Vector3.new(60,2,0)}\n"
    "local UIManager={GetTargetGuiManager=function() return {Refresh=function() end,RefreshHits=function() end} end,HasShowingWindow=function() return false end}\n"
    "local function RestoreHiddenPlayers() end\n"
    "local function SyncHiddenPlayers() end\n"
    "local ClientAutomationController={SyncMachineWorking=function() end}\n"
    "local ClientPaintController={StepPaintRender=function(self) if self.view then self.view:Update(self.paintId) end end,StepPaintAssistHint=function() end}\n"
    "local ClientHudAndNoticeController=require('./ClientHudAndNoticeController')\n"
    "local paintEnv={}\n"
    "local function AsPaintState(self) return self end\n"
    "local function AsHudState(self) return self end\n"
    "local function PaintCallbacks() return {} end\n"
    "local HudCallbacks\n"
    "local Client={}\n"
    "Client.__index=Client\n"
)
(OUT / "StationClient.luau").write_text(client_prefix + "\n".join(client_parts) + "\nreturn Client\n", encoding="utf-8")
subprocess.run(["lune", "run", str(OUT / "test_station_and_potions.luau")], cwd=ROOT, check=True)
(OUT / "test_m3_automation.luau").write_text((ROOT / "Tools/Gameplay/test_m3_automation.luau").read_text(encoding="utf-8"), encoding="utf-8")
subprocess.run(["lune", "run", str(OUT / "test_m3_automation.luau")], cwd=ROOT, check=True)
cart_src = (client / "ClientCarryCart.luau").read_text(encoding="utf-8")
cart_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Vector3,CFrame=R.Vector3,R.CFrame\n"
    "local B=require('./StationPotionBoundary')\n"
    "local Players,workspace=B.Players,B.workspace\n"
)
(OUT / "ClientCarryCart.luau").write_text(
    cart_prefix + cart_src[cart_src.index("local ClientCarryCart = {}"):],
    encoding="utf-8",
)
(OUT / "test_m4_automation.luau").write_text((ROOT / "Tools/Gameplay/test_m4_automation.luau").read_text(encoding="utf-8"), encoding="utf-8")
subprocess.run(["lune", "run", str(OUT / "test_m4_automation.luau")], cwd=ROOT, check=True)

# World prompts use production rules/controller with only native service boundaries mocked.
subprocess.run(["python",str(ROOT/"Tools/Gameplay/test_world_interaction.py")],cwd=ROOT,check=True)
subprocess.run([sys.executable,str(ROOT/"Tools/Gameplay/test_white_presentation.py")],cwd=ROOT,check=True)
subprocess.run(["lune", "run", str(ROOT / "Tools/Gameplay/test_a05_view.luau")], cwd=ROOT, check=True)
subprocess.run(["lune", "run", str(ROOT / "Tools/Gameplay/test_m2_assets.luau")], cwd=ROOT, check=True)

# Exercise FixedCamera, PaintCamera, and Scene.CameraPose.
(OUT / "FixedCameraBoundary.luau").write_text((ROOT / "Tools/Gameplay/FixedCameraBoundary.luau").read_text(encoding="utf-8"), encoding="utf-8")
fixed_cam_prefix = (
    "local B=require('./FixedCameraBoundary')\n"
    "local R=B.R\n"
    "local Instance,Vector3,CFrame,Color3,Enum,TweenInfo=R.Instance,R.Vector3,R.CFrame,R.Color3,R.Enum,B.TweenInfo\n"
    "local Players,TweenService,Workspace=B.Players,B.TweenService,B.Workspace\n"
)
(OUT / "FixedCamera.luau").write_text(fixed_cam_prefix + fixed_cam_body, encoding="utf-8")
paint_cam_src = (client / "PaintCamera.luau").read_text(encoding="utf-8")
paint_cam_body = paint_cam_src[paint_cam_src.index("local Controller = {}"):]
paint_cam_prefix = (
    "local B=require('./FixedCameraBoundary')\n"
    "local R=B.R\n"
    "local Vector3,CFrame,workspace=R.Vector3,R.CFrame,B.workspace\n"
    "local Players=B.Players\n"
    "local Config=require('./GameConfig')\n"
    "local FixedCamera=require('./FixedCamera')\n"
)
(OUT / "PaintCamera.luau").write_text(paint_cam_prefix + paint_cam_body, encoding="utf-8")
cam_scene_prefix = (
    "local R=require('@lune/roblox')\n"
    "local Instance,Vector3,CFrame,Enum=R.Instance,R.Vector3,R.CFrame,R.Enum\n"
    "local B=require('./StationPotionBoundary')\n"
    "local workspace,RaycastParams,PhysicsService=B.workspace,B.RaycastParams,B.PhysicsService\n"
    "local Physics=require('./PhysicsConfig')\n"
    "local Config=require('./GameConfig')\n"
    "local ThrowArc=require('./ThrowArc')\n"
    "local PaintRotation=require('./PaintRotation')\n"
    "local BodyPlacementMarkers=require('./BodyPlacementMarkers')\n"
    "local FixedCamera=require('./StationFixedCamera')\n"
    "local CageGeometry=require('./CageGeometry')\n"
    "local StreetZones=require('./StreetWalkZones')\n"
)
# Reuse StationPotionBoundary workspace with a CameraMarker inside RuneBodyTable for CameraPose verification.
cam_scene_setup = (
    "local _tbl = B.workspace:FindFirstChild('NeonContractDistrict'):FindFirstChild('RuneBodyTable')\n"
    "if _tbl and not _tbl:FindFirstChild('CameraMarker') then\n"
    " local _m = Instance.new('Part'); _m.Name = 'CameraMarker'; _m.Transparency = 0.5\n"
    " _m:SetAttribute('CameraMarker', true)\n"
    " _m.CFrame = CFrame.new(-16, 13, 9) * CFrame.Angles(-0.5, 0, 0); _m.Parent = _tbl\n"
    "end\n"
)
(OUT / "CameraScene.luau").write_text(cam_scene_prefix + cam_scene_setup + scene_body, encoding="utf-8")
(OUT / "test_fixed_camera.luau").write_text((ROOT / "Tools/Gameplay/test_fixed_camera.luau").read_text(encoding="utf-8"), encoding="utf-8")
subprocess.run(["lune", "run", str(OUT / "test_fixed_camera.luau")], cwd=ROOT, check=True)

# Exercise the production collision matrix and cage geometry with a mocked PhysicsService.
collision_source = (server / "CollisionGroups.luau").read_text(encoding="utf-8")
(OUT / "CollisionGroups.luau").write_text(
    "local PhysicsService=require('./CagePhysicsBoundary')\nlocal Physics=require('./PhysicsConfig')\n"
    + collision_source[collision_source.index("local CollisionGroups ="):],
    encoding="utf-8",
)
(OUT / "CagePhysicsBoundary.luau").write_text(
    "local S={registrations=0};local groups={Default=true,Custom=true};local pairsByGroup={}\n"
    "function S:IsCollisionGroupRegistered(name) return groups[name]==true end\n"
    "function S:RegisterCollisionGroup(name) assert(not groups[name]);groups[name]=true;self.registrations+=1 end\n"
    "function S:GetRegisteredCollisionGroups() local out={} for n in groups do table.insert(out,{name=n}) end return out end\n"
    "function S:CollisionGroupSetCollidable(a,b,v) assert(groups[a] and groups[b]);pairsByGroup[a]=pairsByGroup[a] or {};pairsByGroup[b]=pairsByGroup[b] or {};pairsByGroup[a][b]=v;pairsByGroup[b][a]=v end\n"
    "function S:CollisionGroupsAreCollidable(a,b) assert(groups[a] and groups[b]);return not pairsByGroup[a] or pairsByGroup[a][b]~=false end\n"
    "S:CollisionGroupSetCollidable('Default','Custom',false);return S\n",
    encoding="utf-8",
)
carry_source = (server / "Carry.luau").read_text(encoding="utf-8")
(OUT / "CageCarry.luau").write_text(
    "local R=require('@lune/roblox')\nlocal Vector3,Enum=R.Vector3,R.Enum\nlocal B=require('./CageCarryBoundary')\n"
    "local Carry,Config,Ragdoll,Scene,Players={},require('./PhysicsConfig'),B.Ragdoll,B.Scene,B.Players\n"
    "local CageGeometry=require('./CageGeometry')\n"
    "local SetOwner,BodyTorso=B.SetOwner,B.BodyTorso\n"
    "local workspace,RaycastParams=B.workspace,B.RaycastParams\n"
    + carry_source[carry_source.index("function Carry.Contain("):carry_source.index("function Carry.ReleaseIntoChute(")]
    + carry_source[carry_source.index("local groundProbeCast"):carry_source.index("local function AltarRestOffset(")]
    + "\nreturn Carry\n",
    encoding="utf-8",
)
(OUT / "CageCarryBoundary.luau").write_text(
    """local R=require('@lune/roblox')
local B={changes={}}
local function record(value) table.insert(B.changes,value) end
B.Ragdoll={
    SetCageContained=function(model,cage) model.cage=cage;record(cage or 'clear') end,
    SetThrowPhysics=function(_,inFlight) assert(not inFlight);record('ground physics') end,
    LimitVelocity=function() end,
}
B.BodyTorso=function(model) return model.torso end
B.SetOwner=function(_,owner) assert(owner==nil);record('server owner') end
B.Players={online={},GetPlayerByUserId=function(self,uid) return self.online[uid] end}
B.RaycastParams={new=function() return {} end}
B.workspace={Raycast=function() return nil end}
B.Scene={
    CageAt=function(pos,allowChute) if allowChute and pos.X>=0 and pos.X<10 then return 'Chute' end end,
    CageRetains=function(_,pos) return pos.X>=0 and pos.X<11 end,
    ClampToCage=function(_,pos) return R.Vector3.new(math.clamp(pos.X, 0.35, 9.65), pos.Y, pos.Z) end,
    IsSoftCageEnabled=function() return false end,
    CageFloor=function() return nil end,
    CageInset=function() return 0 end,
    ChuteLandingContains=function(pos) return pos.X>=0 and pos.X<11 end,
    PoolBasinContains=function() return false end,
}
return B
""",
    encoding="utf-8",
)
(OUT / "test_cage_physics.luau").write_bytes((ROOT / "Tools/Gameplay/test_cage_physics.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_cage_physics.luau")], cwd=ROOT, check=True)
(OUT / "test_cage_stack.luau").write_bytes((ROOT / "Tools/Gameplay/test_cage_stack.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_cage_stack.luau")], cwd=ROOT, check=True)
(OUT / "test_body_placement_markers.luau").write_bytes((ROOT / "Tools/Gameplay/test_body_placement_markers.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_body_placement_markers.luau")], cwd=ROOT, check=True)
(OUT / "test_gun_strafe.luau").write_bytes((ROOT / "Tools/Gameplay/test_gun_strafe.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_gun_strafe.luau")], cwd=ROOT, check=True)

for horror_name in ("HorrorTypes", "WallRitualPatternData", "WallRitualPngTemplates", "WallRitualSigilData", "HorrorRules"):
    src = (shared / (horror_name + ".luau")).read_text(encoding="utf-8")
    src = src.replace("require(script.Parent.HorrorTypes)", "require('./HorrorTypes')")
    if horror_name == "HorrorRules":
        src = "local Vector3 = require('@lune/roblox').Vector3\n" + src
    elif horror_name in ("WallRitualPatternData", "WallRitualPngTemplates", "WallRitualSigilData"):
        src = "local R = require('@lune/roblox')\nlocal Vector2, Color3 = R.Vector2, R.Color3\n" + src
        src = src.replace("require(script.Parent.WallRitualPngTemplates)", "require('./WallRitualPngTemplates')")
        src = src.replace("require(script.Parent.WallRitualSigilData)", "require('./WallRitualSigilData')")
        src = src.replace("require(script.Parent.RuneStudioStore)", "require('./RuneStudioStore')")
    (OUT / (horror_name + ".luau")).write_text(src, encoding="utf-8")

hud_src = (client / "Horror" / "HorrorHudView.luau").read_text(encoding="utf-8")
hud_prefix = """local R = require('@lune/roblox')
local Color3, UDim2, Vector2 = R.Color3, R.UDim2, R.Vector2
local os = { clock = function() return 100 end }
local Config = require('./GameConfig')
local GameTexts = require('./GameTexts')
local HorrorRules = require('./HorrorRules')
local HorrorTypes = require('./HorrorTypes')
local Sound: { calls: { any }, Play: (name: string, pos: any, mult: any, looped: any) -> () } = {
    calls = {},
    Play = function() end,
}
Sound.Play = function(name, pos, mult, looped)
    table.insert(Sound.calls, { name = name, pos = pos, mult = mult, looped = looped })
end
local TranslationTool = { Translate = function(_, s) return s end }
local TextFitting = { FitTextLabel = function(label) return label.TextSize end }
local ProcessingText = {
    new = function()
        return { Bind = function() end, Clear = function() end, Destroy = function() end }
    end
}
local module = { Sound = Sound }
"""
hud_body = hud_src[hud_src.index("local HorrorHudView = {}"):]
hud_body = hud_body.replace("return HorrorHudView", "module.View = HorrorHudView\nreturn module")
(OUT / "HorrorHudView.luau").write_text(hud_prefix + hud_body, encoding="utf-8")

(OUT / "test_horror_rules.luau").write_bytes((ROOT / "Tools/Gameplay/test_horror_rules.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_horror_rules.luau")], cwd=ROOT, check=True)

plugin_core = ROOT / "Tools/Plugins/RuneStudio/Core"
(OUT / "RuneStudio_Base64.luau").write_text((plugin_core / "Base64.luau").read_text(encoding="utf-8"), encoding="utf-8")
for baker_name in ("TotemBaker", "RitualBaker"):
    b_src = (plugin_core / (baker_name + ".luau")).read_text(encoding="utf-8")
    b_src = "local R = require('@lune/roblox')\nlocal Vector2, Vector3 = R.Vector2, R.Vector3\n" + b_src
    b_src = b_src.replace("require(script.Parent.Base64)", "require('./RuneStudio_Base64')")
    (OUT / ("RuneStudio_" + baker_name + ".luau")).write_text(b_src, encoding="utf-8")
(OUT / "test_rune_studio.luau").write_bytes((ROOT / "Tools/Gameplay/test_rune_studio.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_rune_studio.luau")], cwd=ROOT, check=True)


def check_w50_regressions() -> None:
    monster_core = (ROOT / "Scripts-Game/ServerStorage/Scripts/Horror/MonsterCore.luau").read_text(encoding="utf-8")
    assert "pathComputing" in monster_core and "pathToken" in monster_core, "MonsterCore must use async path guard"
    assert "searchPauseStartedAt" in monster_core and "searchPauseBaseDir" in monster_core, (
        "MonsterCore Search pause must keep fixed start time and base direction"
    )
    assert "ApplyLookSweep(entity, now, entity.lastMoveCheckAt, entity.logicalFacing" not in monster_core, (
        "MonsterCore Search pause must not pass mutable lastMoveCheckAt/logicalFacing"
    )

    wbpm = (client / "WhiteBodyPresentationManager/init.luau").read_text(encoding="utf-8")
    assert "overlay.LocalTransparencyModifier = baseDecal.LocalTransparencyModifier" in wbpm, (
        "EnsureOverlayDecal must inherit LocalTransparencyModifier"
    )
    assert "if not active or preservePose or overflowRecycle then os.clock() else nil" in wbpm, (
        "SetupLocalCageState must use os.clock() and activate overflowRecycle"
    )

    ui_mgr = (client / "UIManager/init.luau").read_text(encoding="utf-8")
    assert "if not gui.IgnoreGuiInset then point -= guiService:GetGuiInset() end" not in ui_mgr, (
        "InsideModalContent must unify on GetModalPointerPosition"
    )

    gun_ctrl = (client / "ClientGunController.luau").read_text(encoding="utf-8")
    assert gun_ctrl.count("LoadLocalAnimations(") >= 4, (
        "ClientGunController must retry LoadLocalAnimations on equip and TryFire"
    )

    proc_mgr = (ROOT / "Scripts-Game/ServerStorage/Scripts/ProcessingManager.luau").read_text(encoding="utf-8")
    paint_ctrl = (ROOT / "Scripts-Game/ServerStorage/Scripts/Processing/PaintSessionController.luau").read_text(encoding="utf-8")
    carry_ctrl = (ROOT / "Scripts-Game/ServerStorage/Scripts/Processing/CarryThrowController.luau").read_text(encoding="utf-8")
    assert "lastBrushVisible" in paint_ctrl and "if visible and not glow and now - last < 0.045" not in paint_ctrl, (
        "PaintBrush throttle must apply uniformly regardless of brushGlow and deduplicate visible=false"
    )
    assert "spin = item.poolToss.spin" in proc_mgr, "Snapshot().toss must forward poolToss.spin"
    assert "overflowToPool = carryOverflowCount - spawnCount" in carry_ctrl, (
        "ReleasePlayer must cap spawned overflow bodies by MaximumBodies and move excess to poolOverflowCount"
    )

    carry = (ROOT / "Scripts-Game/ServerStorage/Scripts/Carry.luau").read_text(encoding="utf-8")
    assert 'ReleaseContacts' in carry and 'Instance.new("NoCollisionConstraint")' not in carry, (
        "Carry.ReleaseContacts must use ReleaseGroup instead of creating NoCollisionConstraint instances"
    )
    assert "model:PivotTo(toss.rest)\n\tlocal pivot = model:GetPivot()" in carry, (
        "AdvanceAltarToss must read pivot after PivotTo(toss.rest)"
    )

    client_proc = (client / "ClientProcessingManager.luau").read_text(encoding="utf-8")
    assert "SyncHiddenPlayers(self)" not in client_proc, (
        "ClientProcessingManager must hide players via events rather than 10Hz polling"
    )

    monster_view = (client / "Horror/MonsterClientView.luau").read_text(encoding="utf-8")
    assert "ResolveEggModel(" in monster_view, "MonsterClientView must cache active egg model reference"

    quick_view = (client / "QuickCommandView.luau").read_text(encoding="utf-8")
    assert "if changed and self.frame then" in quick_view, (
        "QuickCommandView.SetToggleStates must require changed and self.frame"
    )


check_w50_regressions()

(OUT / "test_lobby_team_rules.luau").write_bytes((ROOT / "Tools/Gameplay/test_lobby_team_rules.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_lobby_team_rules.luau")], cwd=ROOT, check=True)


def check_bullet_passive_ssot() -> None:
    (OUT / "test_bullet_passive_ssot.luau").write_text(
        """local Config = require('./GameConfig')
local GameData = require('./GameData')
local BulletPassiveRules = require('./BulletPassiveRules')

assert(Config.Combat.Gun.Passive == nil, 'GameConfig.Combat.Gun.Passive must be removed')

local tier5 = GameData.GetWeaponByLevel(5)
assert(tier5 ~= nil, 'Weapon 5 must exist')
assert(math.abs(BulletPassiveRules.GetBulletRadiusBonus(tier5) - 0.8) < 1e-6, 'IonCannon hitRadiusBonus must be 0.8')
assert(math.abs(BulletPassiveRules.GetOverloadEffectDuration() - 1.2) < 1e-6, 'Overload effectDuration must be 1.2')
assert(math.abs(BulletPassiveRules.GetChainBeamDuration() - 0.2) < 1e-6, 'ChainLightning effectDuration must be 0.2')
assert(math.abs(BulletPassiveRules.GetDefaultFreezeSlowFactor() - 0.35) < 1e-6, 'Freeze slowFactor must be 0.35')

local tier4 = GameData.GetWeaponByLevel(4)
assert(tier4 ~= nil, 'Weapon 4 must exist')
local maxJumps, baseChainDamage, jumpRadius, decayPerJump, minRatio = BulletPassiveRules.GetChainLightningParams(tier4)
assert(maxJumps == 4 and baseChainDamage == math.round(tier4.damage * 0.7) and jumpRadius == 18, 'ChainLightning level 2 params must match')
assert(math.abs((decayPerJump or 0) - 0.15) < 1e-6 and math.abs((minRatio or 0) - 0.2) < 1e-6, 'ChainLightning minRatio must come from BulletPassiveData')

local overloadOnly = table.clone(tier5)
overloadOnly.passiveIonCannon = 0
assert(BulletPassiveRules.GetBulletHitDamage(overloadOnly, 0, 0) == 60, 'Overload damageBonus 0.2 must scale 50 -> 60')
assert(BulletPassiveRules.GetBulletHitDamage(tier5, 0, 0) == 84, 'Overload 1.2 * IonCannon3 1.4 must scale 50 -> 84')

print('PASS: BulletPassive SSOT checks')
""",
        encoding="utf-8",
    )
    subprocess.run(["lune", "run", str(OUT / "test_bullet_passive_ssot.luau")], cwd=ROOT, check=True)

    npc_src = (server / "NPC.luau").read_text(encoding="utf-8")
    monster_src = (server / "Horror/MonsterCore.luau").read_text(encoding="utf-8")
    assert "gun.Passive" not in npc_src, "NPC.luau must not read Config.Combat.Gun.Passive"
    assert "gun.Passive" not in monster_src, "MonsterCore.luau must not read Config.Combat.Gun.Passive"


check_bullet_passive_ssot()

(OUT / "SettlementRules.luau").write_text((shared / "SettlementRules.luau").read_text(encoding="utf-8"), encoding="utf-8")
(OUT / "test_settlement_rules.luau").write_bytes((ROOT / "Tools/Gameplay/test_settlement_rules.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_settlement_rules.luau")], cwd=ROOT, check=True)

(OUT / "test_diamond_upgrades.luau").write_bytes((ROOT / "Tools/Gameplay/test_diamond_upgrades.luau").read_bytes())
subprocess.run(["lune", "run", str(OUT / "test_diamond_upgrades.luau")], cwd=ROOT, check=True)


def check_street_population_scaling() -> None:
    (OUT / "StreetRules.luau").write_text((shared / "StreetRules.luau").read_text(encoding="utf-8"), encoding="utf-8")
    (OUT / "test_street_population_scaling.luau").write_text(
        """local Config = require('./GameConfig')
local StreetRules = require('./StreetRules')

local cfg = Config.Npc.Street
assert(StreetRules.ComputeTargetPopulation({}, {}, cfg) == 4, '0 players, 0 brutes must clamp to 4')
assert(StreetRules.ComputeTargetPopulation({ { weapon = 1, carryTool = 1 } }, {}, cfg) == 4, '1 Lv1 player must be 4')
assert(StreetRules.ComputeTargetPopulation({ { weapon = 3, carryTool = 3 } }, {}, cfg) == 6, '1 Lv3/3 player must be 6')
assert(StreetRules.ComputeTargetPopulation({ { weapon = 5, carryTool = 5 } }, {}, cfg) == 8, '1 Lv5/5 player must be 8')
assert(
	StreetRules.ComputeTargetPopulation({ { weapon = 3, carryTool = 3 } }, { { weapon = 1, carryTool = 1 } }, cfg) == 9,
	'1 Lv3/3 player + 1 Lv1/1 brute must round 8.5 to 9'
)
assert(
	StreetRules.ComputeTargetPopulation(
		{ { weapon = 4, carryTool = 4 } },
		{ { weapon = 3, carryTool = 3 }, { weapon = 3, carryTool = 3 } },
		cfg
	) == 18,
	'1 Lv4/4 player + 2 Lv3/3 brutes must round 17.5 to 18'
)
assert(
	StreetRules.ComputeTargetPopulation(
		{
			{ weapon = 1, carryTool = 1 },
			{ weapon = 1, carryTool = 1 },
			{ weapon = 1, carryTool = 1 },
			{ weapon = 1, carryTool = 1 },
		},
		{},
		cfg
	) == 10,
	'4 Lv1/1 players must be 10'
)
assert(
	StreetRules.ComputeTargetPopulation(
		{
			{ weapon = 3, carryTool = 3 },
			{ weapon = 3, carryTool = 3 },
			{ weapon = 3, carryTool = 3 },
			{ weapon = 3, carryTool = 3 },
		},
		{},
		cfg
	) == 18,
	'4 Lv3/3 players must be 18'
)
assert(
	StreetRules.ComputeTargetPopulation(
		{
			{ weapon = 5, carryTool = 5 },
			{ weapon = 5, carryTool = 5 },
			{ weapon = 5, carryTool = 5 },
			{ weapon = 5, carryTool = 5 },
		},
		{ { weapon = 5, carryTool = 5 }, { weapon = 5, carryTool = 5 } },
		cfg
	) == 18,
	'Maxed 4 players + 2 brutes must clamp to 18'
)
assert(
	StreetRules.ComputeTargetPopulation(
		{ { weapon = 1, carryTool = 1 }, { weapon = 1, carryTool = 1 } },
		{},
		cfg
	) == 6,
	'Dropping from 4 Lv1/1 players to 2 must reduce target from 10 to 6'
)

print('PASS: Street population scaling checks')
""",
        encoding="utf-8",
    )
    subprocess.run(["lune", "run", str(OUT / "test_street_population_scaling.luau")], cwd=ROOT, check=True)


check_street_population_scaling()


def check_horror_day_config() -> None:
    (OUT / "test_horror_day_config.luau").write_text(
        """local Config = require('./GameConfig')
local HorrorRules = require('./HorrorRules')

assert(Config.MaxHorrorDayIndex == 7, 'MaxHorrorDayIndex must be 7')
assert(Config.HorrorDayData[1].eggHatchSeconds == 52, 'Day 1 eggHatchSeconds must be 52')
assert(Config.HorrorDayData[1].ritualFormSeconds == 42, 'Day 1 ritualFormSeconds must be 42')
assert(Config.HorrorDayData[7].hpDayMultiplier == 1.6, 'Day 7 hpDayMultiplier must be 1.6')

-- 42s with 0.30 initial lit ratio -> 60s full grow seconds
local fullGrow = HorrorRules.ComputeRitualFullGrowSeconds(42, 0.30)
assert(math.abs(fullGrow - 60) < 1e-6, '42s @ 0.30 must convert to 60s fullGrowSeconds, got ' .. tostring(fullGrow))

-- Scaled HP with day multiplier
assert(HorrorRules.ComputeScaledHpWithDayMultiplier(100, 1, 0.35, 1.0) == 100, '1p day1 mult 1.0 -> 100')
assert(HorrorRules.ComputeScaledHpWithDayMultiplier(100, 2, 0.35, 1.5) == 203, '2p day6 mult 1.5 -> ceil(100*1.35*1.5)=203')

-- Exact match, clamp above max, clamp below min, fallback when gap exists
local sparse = {
	[2] = { dayIndex = 2, eggHatchSeconds = 48, ritualFormSeconds = 35, ritualInitialLitRatio = 0.25, hpDayMultiplier = 1.2 },
	[5] = { dayIndex = 5, eggHatchSeconds = 36, ritualFormSeconds = 28, ritualInitialLitRatio = 0.35, hpDayMultiplier = 1.8 },
}
local belowMin = HorrorRules.ResolveHorrorDayConfig(1, sparse, Config.Horror)
assert(belowMin.fromTable and belowMin.eggHatchSeconds == 48, 'Below min day clamps to first row')
local exact2 = HorrorRules.ResolveHorrorDayConfig(2, sparse, Config.Horror)
assert(exact2.fromTable and exact2.eggHatchSeconds == 48 and exact2.ritualFormSeconds == 35, 'Exact match day 2')
local gap4 = HorrorRules.ResolveHorrorDayConfig(4, sparse, Config.Horror)
assert(gap4.fromTable and gap4.eggHatchSeconds == 48 and gap4.hpDayMultiplier == 1.2, 'Gap day 4 falls back to <= 4 (day 2)')
local aboveMax = HorrorRules.ResolveHorrorDayConfig(9, sparse, Config.Horror)
assert(aboveMax.fromTable and aboveMax.eggHatchSeconds == 36 and aboveMax.hpDayMultiplier == 1.8, 'Above max day clamps to day 5')

-- Empty table fallback to GameConfig.Horror defaults
local emptyFallback = HorrorRules.ResolveHorrorDayConfig(3, nil, Config.Horror)
assert(not emptyFallback.fromTable, 'Nil table must set fromTable=false')
assert(emptyFallback.eggHatchSeconds == Config.Horror.CorpseEgg.HatchDuration, 'Fallback eggHatchSeconds')
assert(math.abs(emptyFallback.ritualFormSeconds - Config.Horror.WallRitual.FullGrowSeconds * (1 - Config.Horror.WallRitual.InitialLitRatio)) < 1e-6, 'Fallback ritualFormSeconds')
assert(math.abs(emptyFallback.hpDayMultiplier - (1 + 2 * Config.Horror.Monsters.DayIndexHpScale)) < 1e-6, 'Fallback hpDayMultiplier')

-- Production table sanity
local day1 = HorrorRules.ResolveHorrorDayConfig(1, Config.HorrorDayData, Config.Horror)
local day7 = HorrorRules.ResolveHorrorDayConfig(7, Config.HorrorDayData, Config.Horror)
local day10 = HorrorRules.ResolveHorrorDayConfig(10, Config.HorrorDayData, Config.Horror)
assert(day1.fromTable and day1.fogChaseSeconds == 50, 'Day 1 fogChaseSeconds')
assert(day7.fromTable and day7.hpDayMultiplier == 1.6, 'Day 7 hpDayMultiplier')
assert(day10.fromTable and day10.hpDayMultiplier == 1.6, 'Day 10 clamps to Day 7')

print('PASS: HorrorDayData resolution and scaling checks')
""",
        encoding="utf-8",
    )
    subprocess.run(["lune", "run", str(OUT / "test_horror_day_config.luau")], cwd=ROOT, check=True)


check_horror_day_config()


def check_horror_day_config():
    (OUT / "test_horror_day_config.luau").write_text(
        """local Config = require('./GameConfig')
local HorrorRules = require('./HorrorRules')

assert(Config.MaxHorrorDayIndex == 7, 'MaxHorrorDayIndex must be 7')
assert(Config.HorrorDayData[1].eggHatchSeconds == 52, 'Day 1 eggHatchSeconds must be 52')
assert(Config.HorrorDayData[1].ritualFormSeconds == 42, 'Day 1 ritualFormSeconds must be 42')
assert(Config.HorrorDayData[7].hpDayMultiplier == 1.6, 'Day 7 hpDayMultiplier must be 1.6')

-- 42s with 0.30 initial lit ratio -> 60s full grow seconds
local fullGrow = HorrorRules.ComputeRitualFullGrowSeconds(42, 0.30)
assert(math.abs(fullGrow - 60) < 1e-6, '42s @ 0.30 must convert to 60s fullGrowSeconds, got ' .. tostring(fullGrow))

-- Scaled HP with day multiplier
assert(HorrorRules.ComputeScaledHpWithDayMultiplier(100, 1, 0.35, 1.0) == 100, '1p day1 mult 1.0 -> 100')
assert(HorrorRules.ComputeScaledHpWithDayMultiplier(100, 2, 0.35, 1.5) == 203, '2p day6 mult 1.5 -> ceil(100*1.35*1.5)=203')

-- Exact match, clamp above max, clamp below min, fallback when gap exists
local sparse = {
	[2] = { dayIndex = 2, eggHatchSeconds = 48, ritualFormSeconds = 35, ritualInitialLitRatio = 0.25, hpDayMultiplier = 1.2 },
	[5] = { dayIndex = 5, eggHatchSeconds = 36, ritualFormSeconds = 28, ritualInitialLitRatio = 0.35, hpDayMultiplier = 1.8 },
}
local belowMin = HorrorRules.ResolveHorrorDayConfig(1, sparse, Config.Horror)
assert(belowMin.fromTable and belowMin.eggHatchSeconds == 48, 'Below min day clamps to first row')
local exact2 = HorrorRules.ResolveHorrorDayConfig(2, sparse, Config.Horror)
assert(exact2.fromTable and exact2.eggHatchSeconds == 48 and exact2.ritualFormSeconds == 35, 'Exact match day 2')
local gap4 = HorrorRules.ResolveHorrorDayConfig(4, sparse, Config.Horror)
assert(gap4.fromTable and gap4.eggHatchSeconds == 48 and gap4.hpDayMultiplier == 1.2, 'Gap day 4 falls back to <= 4 (day 2)')
local aboveMax = HorrorRules.ResolveHorrorDayConfig(9, sparse, Config.Horror)
assert(aboveMax.fromTable and aboveMax.eggHatchSeconds == 36 and aboveMax.hpDayMultiplier == 1.8, 'Above max day clamps to day 5')

-- Empty table fallback to GameConfig.Horror defaults
local emptyFallback = HorrorRules.ResolveHorrorDayConfig(3, nil, Config.Horror)
assert(not emptyFallback.fromTable, 'Nil table must set fromTable=false')
assert(emptyFallback.eggHatchSeconds == Config.Horror.CorpseEgg.HatchDuration, 'Fallback eggHatchSeconds')
assert(math.abs(emptyFallback.ritualFormSeconds - Config.Horror.WallRitual.FullGrowSeconds * (1 - Config.Horror.WallRitual.InitialLitRatio)) < 1e-6, 'Fallback ritualFormSeconds')
assert(math.abs(emptyFallback.hpDayMultiplier - (1 + 2 * Config.Horror.Monsters.DayIndexHpScale)) < 1e-6, 'Fallback hpDayMultiplier')

-- Production table sanity
local day1 = HorrorRules.ResolveHorrorDayConfig(1, Config.HorrorDayData, Config.Horror)
local day7 = HorrorRules.ResolveHorrorDayConfig(7, Config.HorrorDayData, Config.Horror)
local day10 = HorrorRules.ResolveHorrorDayConfig(10, Config.HorrorDayData, Config.Horror)
assert(day1.fromTable and day1.fogChaseSeconds == 50, 'Day 1 fogChaseSeconds')
assert(day7.fromTable and day7.hpDayMultiplier == 1.6, 'Day 7 hpDayMultiplier')
assert(day10.fromTable and day10.hpDayMultiplier == 1.6, 'Day 10 clamps to Day 7')

print('PASS: HorrorDayData resolution and scaling checks')
""",
        encoding="utf-8",
    )
    subprocess.run(["lune", "run", str(OUT / "test_horror_day_config.luau")], cwd=ROOT, check=True)


check_horror_day_config()


def check_fog_retreat_rules():
    (OUT / "test_fog_retreat_rules.luau").write_text(
        """local R = require('@lune/roblox')
local Vector3 = R.Vector3
local CFrame = R.CFrame
local Config = require('./GameConfig')
local HorrorRules = require('./HorrorRules')

assert(Config.Horror.FogHunt.EmptyFloorRetreatDelaySeconds == 2.0, 'Default EmptyFloorRetreatDelaySeconds must be 2.0')

-- SelectFarthestPointIndex
assert(HorrorRules.SelectFarthestPointIndex({}, Vector3.new(0, 0, 0)) == nil, 'Empty list must return nil')
local ref = Vector3.new(-74.3, 20.3, -45.5)
local pts = {
	Vector3.new(-64, 20.2, -64),
	Vector3.new(-36, 999.0, -64), -- High Y must be ignored in horizontal distance
	Vector3.new(52, 20.2, -64),
	Vector3.new(22, 20.2, -64),
}
assert(HorrorRules.SelectFarthestPointIndex(pts, ref) == 3, 'Must select horizontally farthest point index 3')
assert(HorrorRules.SelectFarthestPointIndex({ Vector3.new(10, 0, 10) }, ref) == 1, 'Single point must return index 1')

-- SamplePointInBox
local boxCf = CFrame.new(37, 20.7, -64)
local boxSize = Vector3.new(36, 1.0, 14)
local center = HorrorRules.SamplePointInBox(boxCf, boxSize, 2.0, 0.5, 0.5)
assert((center - Vector3.new(37, 20.2, -64)).Magnitude < 1e-4, 'Center sample must lie on box bottom center')
local minCorner = HorrorRules.SamplePointInBox(boxCf, boxSize, 2.0, 0.0, 0.0)
assert((minCorner - Vector3.new(21, 20.2, -69)).Magnitude < 1e-4, 'Min corner sample must apply inset')
local maxCorner = HorrorRules.SamplePointInBox(boxCf, boxSize, 2.0, 1.0, 1.0)
assert((maxCorner - Vector3.new(53, 20.2, -59)).Magnitude < 1e-4, 'Max corner sample must apply inset')
local clamped = HorrorRules.SamplePointInBox(boxCf, Vector3.new(4, 2, 4), 10.0, 1.0, 0.0)
assert((clamped - Vector3.new(37, 19.7, -64)).Magnitude < 1e-4, 'Oversized inset must clamp to centerline')
local rotCf = CFrame.new(10, 5, 20) * CFrame.Angles(0, math.pi * 0.5, 0)
local rotSample = HorrorRules.SamplePointInBox(rotCf, Vector3.new(10, 2, 4), 0.0, 1.0, 0.5)
assert((rotSample - Vector3.new(10, 4, 15)).Magnitude < 1e-3, 'Rotated CFrame sample must transform to world space')

-- StepEmptyFloorRetreatTimer
local e, r = HorrorRules.StepEmptyFloorRetreatTimer(0, true, 5.0, 2.0)
assert(e == 0 and not r, 'Player on floor must reset timer to 0 and return false')
e, r = HorrorRules.StepEmptyFloorRetreatTimer(0, false, 0.8, 2.0)
assert(math.abs(e - 0.8) < 1e-6 and not r, 'Under delay must accumulate and return false')
e, r = HorrorRules.StepEmptyFloorRetreatTimer(e, false, 1.1, 2.0)
assert(math.abs(e - 1.9) < 1e-6 and not r, 'Still under delay must return false')
e, r = HorrorRules.StepEmptyFloorRetreatTimer(e, false, 0.1, 2.0)
assert(math.abs(e - 2.0) < 1e-6 and r, 'At delay threshold must return true')
e, r = HorrorRules.StepEmptyFloorRetreatTimer(e, false, 0.5, 2.0)
assert(math.abs(e - 2.5) < 1e-6 and r, 'Past delay threshold must remain true')
e, r = HorrorRules.StepEmptyFloorRetreatTimer(e, true, 0.2, 2.0)
assert(e == 0 and not r, 'Player returning must reset timer and cancel retreat')

print('PASS: Fog retreat rules checks')
""",
        encoding="utf-8",
    )
    subprocess.run(["lune", "run", str(OUT / "test_fog_retreat_rules.luau")], cwd=ROOT, check=True)


check_fog_retreat_rules()
