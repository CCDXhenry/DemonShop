"""Archive, crop with feathered pure-black edges, and upload DemonShop loading screen artworks to Roblox Open Cloud."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import time
from typing import Any

import numpy as np
from PIL import Image
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "Loading"
UPLOAD_MANIFEST = OUT_DIR / "loading_screens_upload_manifest.json"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

SPECS: list[dict[str, Any]] = [
    {
        "key": "game_rune",
        "source_path": Path(r"C:\Users\herong\Documents\WXWork\1688854709761641\Cache\File\2026-12\01-rune-cartoon-v2.png"),
        "archive_name": "source_01-rune-cartoon-v2.png",
        "output_name": "loading_game_rune.png",
        "crop_box": (492, 92, 1436, 838),  # 944x746, <=1024px so no downscale needed
        "feather_px": 12,
        "output_size": (944, 746),
        "display_name": "DemonShop_Loading_GameRune_v1",
        "description": "DemonShop game place loading screen artwork (cropped rune cartoon)",
    },
    {
        "key": "lobby_workshop",
        "source_path": Path(r"C:\Users\herong\Documents\WXWork\1688854709761641\Cache\File\2026-12\02-workshop-1920x1080.png"),
        "archive_name": "source_02-workshop-1920x1080.png",
        "output_name": "loading_lobby_workshop.png",
        "crop_box": (224, 16, 1668, 956),  # 1444x940 -> Lanczos 1024x667
        "feather_px": 16,
        "output_size": (1024, 667),
        "display_name": "DemonShop_Loading_LobbyWorkshop_v1",
        "description": "DemonShop lobby place loading screen artwork (cropped workshop)",
    },
]


def resolve_api_key(preferred_env: str) -> str:
    for env_name in (preferred_env, "SIXCUBE_ROBLOX_OPENCLOUD_KEY", "ROBLOX_API_KEY"):
        val = os.environ.get(env_name)
        if val:
            return val
    raise SystemExit(f"Missing Open Cloud API key in {preferred_env} / SIXCUBE_ROBLOX_OPENCLOUD_KEY / ROBLOX_API_KEY")


def poll_operation(headers: dict[str, str], op_path: str) -> dict[str, Any]:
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


def resolve_image_id_from_decal(headers: dict[str, str], decal_id: str, poll_result: dict[str, Any] | None = None) -> str:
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

    if poll_result:
        child_ops = poll_result.get("metadata", {}).get("childOperations") or []
        for child_op in child_ops:
            op = str(child_op).lstrip("/")
            if op.startswith("operations/"):
                op = "assets/v1/" + op
            resp = requests.get(f"{API_BASE}/{op}", headers=headers, timeout=30)
            if resp.ok:
                data = resp.json()
                resp_asset = str(data.get("response", {}).get("assetId") or "")
                if resp_asset.isdigit():
                    return resp_asset
                raw_dump = json.dumps(data)
                m = re.search(r'ids\\*"\s*:\s*\[\s*\\*"(\d+)\\*"', raw_dump)
                if m:
                    return m.group(1)
    return ""


def feather_to_black(arr: np.ndarray, feather_px: int) -> np.ndarray:
    h, w, _ = arr.shape
    ys = np.minimum(np.arange(h), np.arange(h)[::-1]).astype(np.float32)
    xs = np.minimum(np.arange(w), np.arange(w)[::-1]).astype(np.float32)
    # 0 at outermost pixel, ramping linearly to 1 at distance == feather_px
    wy = np.clip(ys / float(feather_px), 0.0, 1.0)
    wx = np.clip(xs / float(feather_px), 0.0, 1.0)
    weight = np.minimum(wy[:, None], wx[None, :])[:, :, None]
    out = np.round(arr.astype(np.float32) * weight).clip(0, 255).astype(np.uint8)
    return out


def prepare_images() -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}

    for spec in SPECS:
        src: Path = spec["source_path"]
        archive_path = OUT_DIR / spec["archive_name"]
        if src.is_file():
            if not archive_path.is_file() or archive_path.read_bytes() != src.read_bytes():
                shutil.copy2(src, archive_path)
        elif not archive_path.is_file():
            raise SystemExit(f"Missing source artwork: {src} (and no archive at {archive_path})")

        img = Image.open(archive_path).convert("RGB")
        x0, y0, x1, y1 = spec["crop_box"]
        cropped = img.crop((x0, y0, x1, y1))
        arr = feather_to_black(np.array(cropped), spec["feather_px"])
        feathered = Image.fromarray(arr, mode="RGB")

        target_size: tuple[int, int] = spec["output_size"]
        if feathered.size != target_size:
            feathered = feathered.resize(target_size, Image.Resampling.LANCZOS)

        out_arr = np.array(feathered)
        edge_max = int(max(out_arr[0].max(), out_arr[-1].max(), out_arr[:, 0].max(), out_arr[:, -1].max()))
        if edge_max != 0:
            # Clamp outermost 1px ring strictly to pure black if Lanczos introduced tiny rounding noise
            out_arr[0, :, :] = 0
            out_arr[-1, :, :] = 0
            out_arr[:, 0, :] = 0
            out_arr[:, -1, :] = 0
            feathered = Image.fromarray(out_arr, mode="RGB")
            edge_max = int(max(out_arr[0].max(), out_arr[-1].max(), out_arr[:, 0].max(), out_arr[:, -1].max()))
        assert edge_max == 0, f"Output edge max for {spec['key']} is {edge_max}, expected 0"

        out_path = OUT_DIR / spec["output_name"]
        feathered.save(out_path, format="PNG", optimize=True)
        outputs[spec["key"]] = out_path
        print(
            f"[PREP] {spec['key']} -> {out_path} "
            f"(crop={spec['crop_box']}, size={feathered.size}, edge_max={edge_max}, "
            f"bytes={out_path.stat().st_size})"
        )

    return outputs


def upload_images(outputs: dict[str, Path], api_key_env: str) -> None:
    api_key = resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest: dict[str, Any] = (
        json.loads(UPLOAD_MANIFEST.read_text("utf-8")) if UPLOAD_MANIFEST.is_file() else {}
    )

    for spec in SPECS:
        key = spec["key"]
        png_path = outputs[key]
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            print(f"[SKIP] {key} unchanged -> decal={entry.get('decalAssetId')}, image=rbxassetid://{entry['imageAssetId']}")
            continue

        if not (isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("operation")):
            payload = {
                "assetType": "Decal",
                "displayName": spec["display_name"],
                "description": spec["description"],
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
                raise SystemExit(f"Upload failed for {key}: HTTP {resp.status_code} {resp.text[:800]}")
            entry = {
                "sha256": digest,
                "groupId": GROUP_ID,
                "assetType": "Decal",
                "cropBox": list(spec["crop_box"]),
                "outputSize": list(spec["output_size"]),
                "outputFile": spec["output_name"],
                "operation": resp.json()["path"],
            }
            manifest[key] = entry
            UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        result = entry.get("result") if isinstance(entry.get("result"), dict) and entry["result"].get("done") else poll_operation(headers, entry["operation"])
        decal_id = str(result.get("response", {}).get("assetId") or result.get("path", "").split("/")[-1])
        assert decal_id.isdigit(), f"Missing decalId in {result}"
        image_id = resolve_image_id_from_decal(headers, decal_id, result)
        entry["decalAssetId"] = decal_id
        entry["imageAssetId"] = image_id
        entry["imageUri"] = f"rbxassetid://{image_id}" if image_id else ""
        entry["result"] = result
        manifest[key] = entry
        UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        if image_id:
            print(f"[OK] {key}: decal={decal_id}, image=rbxassetid://{image_id}")
        else:
            raise SystemExit(f"[ERROR] {key}: decal={decal_id}, could not resolve imageAssetId via asset-delivery-api or childOperations")

    print(f"[DONE] Wrote manifest -> {UPLOAD_MANIFEST}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prep-only", action="store_true", help="Only archive/crop/feather without uploading")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    outputs = prepare_images()
    if not args.prep_only:
        upload_images(outputs, args.api_key_env)


if __name__ == "__main__":
    main()
