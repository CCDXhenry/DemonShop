"""Upload Settlement victory/defeat skull icons to Roblox Open Cloud and update horror_ui_assets.json."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import time
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "Horror"
ASSETS_JSON = ROOT / "Assets" / "UI" / "horror_ui_assets.json"
UPLOAD_MANIFEST = OUT_DIR / "settlement_icons_upload_manifest.json"
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

SPECS = [
    (
        "icon_settlement_win_skull",
        OUT_DIR / "icon_settlement_win_skull.png",
        "SettlementWinSkull",
        "Victory demon skull icon with broken horn and steam",
    ),
    (
        "icon_settlement_fail_skull",
        OUT_DIR / "icon_settlement_fail_skull.png",
        "SettlementFailSkull",
        "Defeat demon skull icon with smug raised eyebrow",
    ),
]


def poll_op(headers: dict[str, str], op_path: str) -> dict:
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
    raise TimeoutError(f"Timed out: {op}")


def resolve_image_id(headers: dict[str, str], decal_id: str, poll_result: dict) -> str:
    for _ in range(3):
        dl = requests.get(f"{API_BASE}/asset-delivery-api/v1/assetId/{decal_id}", headers=headers, timeout=30)
        if dl.ok:
            loc = dl.json().get("location")
            if loc:
                xml_resp = requests.get(loc, timeout=30)
                if xml_resp.ok:
                    m = re.search(rb"id=(\d+)", xml_resp.content)
                    if m:
                        return m.group(1).decode("ascii")
        elif dl.status_code in (401, 403):
            break
        time.sleep(1.0)
    for child_op in poll_result.get("metadata", {}).get("childOperations") or []:
        op = str(child_op).lstrip("/")
        if op.startswith("operations/"):
            op = "assets/v1/" + op
        resp = requests.get(f"{API_BASE}/{op}", headers=headers, timeout=30)
        if resp.ok:
            data = resp.json()
            resp_asset = str(data.get("response", {}).get("assetId") or "")
            if resp_asset.isdigit():
                return resp_asset
            m = re.search(r'ids\\*"\s*:\s*\[\s*\\*"(\d+)\\*"', json.dumps(data))
            if m:
                return m.group(1)
    return ""


def main() -> None:
    api_key = os.environ.get("SIXCUBE_ROBLOX_OPENCLOUD_KEY") or os.environ.get("ROBLOX_API_KEY")
    assert api_key, "Missing SIXCUBE_ROBLOX_OPENCLOUD_KEY"
    headers = {"x-api-key": api_key}
    manifest = json.loads(UPLOAD_MANIFEST.read_text("utf-8")) if UPLOAD_MANIFEST.is_file() else {}
    assets_json = json.loads(ASSETS_JSON.read_text("utf-8")) if ASSETS_JSON.is_file() else {}

    for key, png_path, display_name, desc in SPECS:
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            uri = f"rbxassetid://{entry['imageAssetId']}"
            assets_json[key] = uri
            print("[SKIP]", key, uri)
            continue

        payload = {
            "assetType": "Decal",
            "displayName": display_name,
            "description": desc,
            "creationContext": {"creator": {"groupId": GROUP_ID}},
        }
        with png_path.open("rb") as f:
            resp = requests.post(
                f"{API_BASE}/assets/v1/assets",
                headers=headers,
                files={
                    "request": (None, json.dumps(payload), "application/json"),
                    "fileContent": (png_path.name, f, "image/png"),
                },
                timeout=60,
            )
        assert resp.status_code in (200, 201, 202), f"HTTP {resp.status_code}: {resp.text[:500]}"
        entry = {
            "sha256": digest,
            "groupId": GROUP_ID,
            "assetType": "Decal",
            "operation": resp.json()["path"],
        }
        manifest[key] = entry
        UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        res = poll_op(headers, entry["operation"])
        decal_id = str(res.get("response", {}).get("assetId") or res.get("path", "").split("/")[-1])
        image_id = resolve_image_id(headers, decal_id, res)
        assert image_id, f"Could not resolve image_id for {key} decal={decal_id}"
        entry["decalAssetId"] = decal_id
        entry["imageAssetId"] = image_id
        entry["result"] = res
        manifest[key] = entry
        UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        uri = f"rbxassetid://{image_id}"
        assets_json[key] = uri
        print("[OK]", key, uri)

    ASSETS_JSON.write_text(json.dumps(assets_json, indent=2) + "\n", encoding="utf-8")
    print("Updated", ASSETS_JSON)


if __name__ == "__main__":
    main()
