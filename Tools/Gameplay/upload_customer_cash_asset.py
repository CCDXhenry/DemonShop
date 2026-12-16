"""Idempotently upload CustomerCash FBX model and albedo PNG texture to Roblox Open Cloud (groupId=33977495)."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import time
import requests

ROOT = Path(__file__).resolve().parents[2]
DIR = ROOT / "Assets/Models/CustomerCash"
MANIFEST = DIR / "upload.json"
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

ASSETS: list[tuple[str, str, str, str, str, str]] = [
    (
        "CustomerCash",
        "CustomerCash.fbx",
        "Model",
        "model/fbx",
        "DemonShop_CustomerCash_v1",
        "Stylized 3-layer green cash bundle with gold waist band for customer payout VFX",
    ),
    (
        "CustomerCash_Albedo",
        "CustomerCash_Albedo.png",
        "Decal",
        "image/png",
        "DemonShop_CustomerCash_Albedo_v1",
        "Albedo UV atlas texture for stylized CustomerCash bundle",
    ),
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

    for key, filename, asset_type, mime_type, display_name, desc in ASSETS:
        file_path = DIR / filename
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
                        "fileContent": (filename, f, mime_type),
                    },
                    timeout=60,
                )
            if resp.status_code not in (200, 201, 202):
                raise SystemExit(f"Upload failed for {key}: HTTP {resp.status_code} {resp.text[:800]}")
            entry = {"sha256": digest, "groupId": GROUP_ID, "operation": resp.json()["path"]}
            state[key] = entry
            MANIFEST.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")

        result = poll_operation(headers, entry["operation"])
        asset_id = str(result.get("response", {}).get("assetId", ""))
        assert asset_id.isdigit(), f"Missing assetId in {result}"
        entry["result"] = result
        entry["assetId"] = asset_id
        state[key] = entry
        MANIFEST.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
        print(f"[OK] {key} -> assetId={asset_id}")


if __name__ == "__main__":
    main()
