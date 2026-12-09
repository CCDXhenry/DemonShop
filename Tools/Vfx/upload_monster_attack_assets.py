"""Idempotently upload MonsterAttack 3D VFX meshes (FBX) and textures (PNG) to Roblox Open Cloud (groupId=33977495)."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import time
import requests

ROOT = Path(__file__).resolve().parents[2]
BASE_DIR = ROOT / "Assets/Vfx/MonsterAttack"
MANIFEST = BASE_DIR / "upload_manifest.json"
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

ASSETS: list[tuple[str, str, str, str, str, str]] = [
    # (key, rel_path, asset_type, mime_type, display_name, description)
    ("VfxSlashCrescent", "meshes/VfxSlashCrescent.fbx", "Model", "model/fbx", "DemonShop_VfxSlashCrescent_v1", "Crescent melee slash 3D VFX mesh"),
    ("VfxClawTear", "meshes/VfxClawTear.fbx", "Model", "model/fbx", "DemonShop_VfxClawTear_v1", "Triple curved monster claw tear 3D VFX mesh"),
    ("VfxShockRing", "meshes/VfxShockRing.fbx", "Model", "model/fbx", "DemonShop_VfxShockRing_v1", "Shockwave impact ring 3D VFX mesh"),
    ("VfxVoidRift", "meshes/VfxVoidRift.fbx", "Model", "model/fbx", "DemonShop_VfxVoidRift_v1", "Abyssal jagged void rift ring 3D VFX mesh"),
    ("claw_beam_energy", "textures/claw_beam_energy.png", "Decal", "image/png", "DemonShop_VfxBeamEnergy_v1", "Monster attack forearm energy vein beam texture"),
    ("claw_trail_slash", "textures/claw_trail_slash.png", "Decal", "image/png", "DemonShop_VfxClawTrail_v1", "Monster attack triple claw slash trail texture"),
    ("dark_smoke_trail", "textures/dark_smoke_trail.png", "Decal", "image/png", "DemonShop_VfxDarkSmokeTrail_v1", "Monster attack dark twin smoke trail texture"),
    ("vfx_flash_core", "textures/vfx_flash_core.png", "Decal", "image/png", "DemonShop_VfxFlashCore_v1", "Monster attack bright core flash star texture"),
    ("vfx_sparks_shard", "textures/vfx_sparks_shard.png", "Decal", "image/png", "DemonShop_VfxSparksShard_v1", "Monster attack spark diamond shard texture"),
    ("vfx_flipbook_burst_4x4", "textures/vfx_flipbook_burst_4x4.png", "Decal", "image/png", "DemonShop_VfxFlipbookBurst4x4_v1", "Monster attack 4x4 radial burst flipbook texture"),
    ("vfx_flipbook_darksmoke_4x4", "textures/vfx_flipbook_darksmoke_4x4.png", "Decal", "image/png", "DemonShop_VfxFlipbookDarkSmoke4x4_v1", "Monster attack 4x4 dark twin smoke flipbook texture"),
]


def resolve_api_key(preferred_env: str) -> str:
    for env_name in (preferred_env, "SIXCUBE_ROBLOX_OPENCLOUD_KEY", "ROBLOX_API_KEY"):
        val = os.environ.get(env_name)
        if val:
            return val
    raise SystemExit(f"Missing Open Cloud API key in {preferred_env} / SIXCUBE_ROBLOX_OPENCLOUD_KEY / ROBLOX_API_KEY")


def poll_operation(headers: dict[str, str], op_path: str) -> dict:
    op = op_path.lstrip("/")
    if op.startswith("operations/"):
        op = "assets/v1/" + op
    for _ in range(45):
        resp = requests.get(f"{API_BASE}/{op}", headers=headers, timeout=30)
        if resp.status_code == 429:
            time.sleep(2.5)
            continue
        resp.raise_for_status()
        res = resp.json()
        if res.get("done"):
            if res.get("error"):
                raise RuntimeError(f"Upload failed: {json.dumps(res)}")
            return res
        time.sleep(2.0)
    raise TimeoutError(f"Operation timed out: {op}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    api_key = resolve_api_key(args.api_key_env)
    headers = {"x-api-key": api_key}
    state = json.loads(MANIFEST.read_text("utf-8")) if MANIFEST.is_file() else {}

    for key, rel_path, asset_type, mime_type, display_name, desc in ASSETS:
        file_path = BASE_DIR / rel_path
        assert file_path.is_file(), f"Missing asset file: {file_path}"
        digest = hashlib.sha256(file_path.read_bytes()).hexdigest()
        entry = state.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("assetId"):
            print(f"[SKIP] {key} unchanged, assetId={entry['assetId']}")
            continue

        if not (isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("operation")):
            payload = {
                "assetType": asset_type,
                "displayName": display_name,
                "description": desc,
                "creationContext": {"creator": {"groupId": GROUP_ID}},
            }
            with file_path.open("rb") as f:
                resp = requests.post(
                    f"{API_BASE}/assets/v1/assets",
                    headers=headers,
                    files={
                        "request": (None, json.dumps(payload), "application/json"),
                        "fileContent": (file_path.name, f, mime_type),
                    },
                    timeout=60,
                )
            if resp.status_code not in (200, 201, 202):
                raise SystemExit(f"Upload failed for {key}: HTTP {resp.status_code} {resp.text[:800]}")
            entry = {
                "sha256": digest,
                "groupId": GROUP_ID,
                "assetType": asset_type,
                "operation": resp.json()["path"],
            }
            state[key] = entry
            MANIFEST.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")

        result = poll_operation(headers, entry["operation"])
        asset_id = str(result.get("response", {}).get("assetId", ""))
        assert asset_id.isdigit(), f"Missing assetId in {result}"
        entry["assetType"] = asset_type
        entry["assetId"] = asset_id
        entry["result"] = result
        state[key] = entry
        MANIFEST.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
        print(f"[OK] {key} ({asset_type}) -> assetId={asset_id}")


if __name__ == "__main__":
    main()
