"""Idempotently upload 7 WhiteR15 street-wandering face PNGs to Roblox Open Cloud (groupId=33977495) and update face_manifest.json."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import time
from pathlib import Path
from typing import Any

import requests

ROOT = Path(__file__).resolve().parents[2]
FACES_DIR = ROOT / "Assets" / "Models" / "WhiteBody" / "Faces"
MANIFEST_PATH = FACES_DIR / "face_manifest.json"
API_BASE = "https://apis.roblox.com"
GROUP_ID = "33977495"

TARGETS = [
    "Face_Smug",
    "Face_Sleepy",
    "Face_Derpy",
    "Face_SideEye",
    "Face_Whistle",
    "Face_Pout",
    "Face_Happy",
]


def resolve_api_key(preferred_env: str) -> str:
    for env_name in (preferred_env, "SIXCUBE_ROBLOX_OPENCLOUD_KEY", "ROBLOX_API_KEY"):
        val = os.environ.get(env_name)
        if val:
            return val
    raise SystemExit(
        f"Missing Open Cloud API key in {preferred_env} / SIXCUBE_ROBLOX_OPENCLOUD_KEY / ROBLOX_API_KEY"
    )


def load_manifest() -> dict[str, Any]:
    if not MANIFEST_PATH.exists():
        return {"faces": {}}
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    if "faces" not in data or not isinstance(data["faces"], dict):
        data["faces"] = {}
    return data


def save_manifest(manifest: dict[str, Any]) -> None:
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def upload_one_decal(png_path: Path, face_name: str, api_key: str) -> str:
    headers = {"x-api-key": api_key}
    payload = {
        "assetType": "Decal",
        "displayName": f"DemonShop_{face_name}",
        "description": f"WhiteR15 street expression decal ({face_name})",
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
    if resp.status_code not in (200, 201, 202):
        raise RuntimeError(f"Open Cloud upload failed for {face_name} HTTP {resp.status_code}: {resp.text[:1000]}")

    op_path = resp.json()["path"].lstrip("/")
    if op_path.startswith("operations/"):
        op_path = "assets/v1/" + op_path

    result: dict[str, Any] | None = None
    for _ in range(30):
        poll = requests.get(f"{API_BASE}/{op_path}", headers=headers, timeout=30)
        poll.raise_for_status()
        data = poll.json()
        if data.get("done"):
            if data.get("error"):
                raise RuntimeError(f"Open Cloud operation error for {face_name}: {data['error']}")
            result = data.get("response", {})
            break
        time.sleep(2)

    if not result:
        raise RuntimeError(f"Open Cloud upload polling timed out for {face_name}")

    decal_id = str(result.get("assetId") or result.get("path", "").split("/")[-1]).strip()
    if not decal_id.isdigit():
        raise RuntimeError(f"Unexpected decalId for {face_name}: {result}")
    return decal_id


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    api_key = resolve_api_key(args.api_key_env)
    manifest = load_manifest()
    faces = manifest["faces"]

    for face_name in TARGETS:
        png_path = FACES_DIR / f"{face_name}.png"
        if not png_path.exists():
            raise SystemExit(f"Missing PNG file: {png_path}")

        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        existing = faces.get(face_name, {})
        if isinstance(existing, dict) and existing.get("sha256") == digest and existing.get("decalAssetId"):
            print(f"[REUSE] {face_name}: decal={existing['decalAssetId']}, assetId={existing.get('assetId')}")
            continue

        decal_id = upload_one_decal(png_path, face_name, api_key)
        entry: dict[str, Any] = {
            "decalAssetId": decal_id,
            "sha256": digest,
            "file": f"Assets/Models/WhiteBody/Faces/{face_name}.png",
            "source": "vector_4x_supersampled",
        }
        if isinstance(existing, dict) and existing.get("assetId") and existing.get("decalAssetId") == decal_id:
            entry["assetId"] = existing["assetId"]
        faces[face_name] = entry
        save_manifest(manifest)
        print(f"[UPLOADED] {face_name}: Decal={decal_id}")


if __name__ == "__main__":
    main()
