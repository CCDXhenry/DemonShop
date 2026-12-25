"""Prepare and upload DemonShop lobby CreateTeamWindow art assets to Roblox Open Cloud."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import time

import numpy as np
from PIL import Image
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "Lobby"
ASSETS_JSON = ROOT / "Assets" / "UI" / "lobby_team_assets.json"
UPLOAD_MANIFEST = OUT_DIR / "lobby_team_upload_manifest.json"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"


def resolve_api_key(preferred_env: str) -> str:
    for env_name in (preferred_env, "SIXCUBE_ROBLOX_OPENCLOUD_KEY", "ROBLOX_API_KEY"):
        val = os.environ.get(env_name)
        if val:
            return val
    raise SystemExit(
        f"Missing Open Cloud API key in {preferred_env} / SIXCUBE_ROBLOX_OPENCLOUD_KEY / ROBLOX_API_KEY"
    )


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


def resolve_image_id_from_decal(headers: dict[str, str], decal_id: str) -> str:
    for _ in range(10):
        dl = requests.get(
            f"{API_BASE}/asset-delivery-api/v1/assetId/{decal_id}",
            headers=headers,
            timeout=30,
        )
        if dl.ok:
            loc = dl.json().get("location")
            if loc:
                xml_resp = requests.get(loc, timeout=30)
                if xml_resp.ok:
                    m = re.search(rb"id=(\d+)", xml_resp.content)
                    if m:
                        return m.group(1).decode("ascii")
        time.sleep(1.5)
    return ""


def process_chapter_art(src: Path, dst: Path, target_w: int = 776, target_h: int = 472) -> Path:
    """Center-crop and resize chapter card art to exact 2x UI card resolution (388x236 -> 776x472)."""
    img = Image.open(src).convert("RGB")
    sw, sh = img.size
    target_ratio = target_w / target_h
    src_ratio = sw / sh
    if src_ratio > target_ratio:
        crop_w = int(round(sh * target_ratio))
        x0 = (sw - crop_w) // 2
        img = img.crop((x0, 0, x0 + crop_w, sh))
    else:
        crop_h = int(round(sw / target_ratio))
        y0 = (sh - crop_h) // 2
        img = img.crop((0, y0, sw, y0 + crop_h))
    img = img.resize((target_w, target_h), Image.Resampling.LANCZOS)
    img.save(dst, format="PNG")
    return dst


def cutout_lock_icon(src: Path, dst: Path, target_size: int = 256, margin_ratio: float = 0.08) -> Path:
    """Remove dark background (outer, shackle arch, and keyhole fringe) around golden padlock icon."""
    img = Image.open(src).convert("RGB")
    arr = np.array(img).astype(np.float32)
    h, w, _ = arr.shape
    lum = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]

    # Solid padlock body/shackle is warm bright gold (high luminance); background and shackle hole are very dark.
    # Use luminance ramp with slight inner erosion feel so no dark brown halo remains.
    alpha = np.clip((lum - 46.0) / 52.0, 0.0, 1.0)

    # Smooth antialiasing near edges while keeping inner dark keyhole completely clean & transparent.
    # Boost edge color saturation slightly so anti-aliased fringe looks golden instead of muddy dark brown.
    edge = (alpha > 0.02) & (alpha < 0.95)
    rgb = arr.copy()
    rgb[edge, 0] = np.clip(rgb[edge, 0] * 1.15, 0.0, 255.0)
    rgb[edge, 1] = np.clip(rgb[edge, 1] * 1.12, 0.0, 255.0)
    rgb[edge, 2] = np.clip(rgb[edge, 2] * 0.95, 0.0, 255.0)

    # Keep alpha strictly 0 for dark glow/background noise so it composites cleanly over purple mist
    alpha = np.where(lum < 42.0, 0.0, alpha)

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[:, :, :3] = np.round(np.clip(rgb, 0.0, 255.0)).astype(np.uint8)
    rgba[:, :, 3] = np.round(alpha * 255.0).astype(np.uint8)

    mask = rgba[:, :, 3] > 20
    ys, xs = np.where(mask)
    if len(xs) == 0 or len(ys) == 0:
        raise RuntimeError("No foreground pixels detected in lock icon")
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    cropped = Image.fromarray(rgba[y0:y1, x0:x1], mode="RGBA")

    max_dim = int(round(target_size * (1.0 - 2.0 * margin_ratio)))
    cw, ch = cropped.size
    scale = min(max_dim / cw, max_dim / ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
    canvas.paste(resized, ((target_size - nw) // 2, (target_size - nh) // 2), resized)
    canvas.save(dst, format="PNG")
    return dst


def upload_assets(specs: list[tuple[str, Path, str, str]], api_key_env: str) -> None:
    api_key = resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest = json.loads(UPLOAD_MANIFEST.read_text("utf-8")) if UPLOAD_MANIFEST.is_file() else {}
    assets_json = json.loads(ASSETS_JSON.read_text("utf-8")) if ASSETS_JSON.is_file() else {}

    for key, png_path, display_name, desc in specs:
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            uri = f"rbxassetid://{entry['imageAssetId']}"
            assets_json[key] = uri
            print(f"[SKIP] {key} unchanged -> {uri}")
            continue

        if not (isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("operation")):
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
            if resp.status_code not in (200, 201, 202):
                raise SystemExit(f"Upload failed for {key}: HTTP {resp.status_code} {resp.text[:800]}")
            entry = {
                "sha256": digest,
                "groupId": GROUP_ID,
                "assetType": "Decal",
                "operation": resp.json()["path"],
            }
            manifest[key] = entry
            UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        result = poll_operation(headers, entry["operation"])
        decal_id = str(result.get("response", {}).get("assetId") or result.get("path", "").split("/")[-1])
        assert decal_id.isdigit(), f"Missing decalId in {result}"
        image_id = resolve_image_id_from_decal(headers, decal_id)
        entry["decalAssetId"] = decal_id
        entry["imageAssetId"] = image_id
        entry["result"] = result
        manifest[key] = entry
        UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        if image_id:
            uri = f"rbxassetid://{image_id}"
            assets_json[key] = uri
            print(f"[OK] {key}: Decal={decal_id}, Image={uri}")
        else:
            print(f"[WARN] {key}: Decal={decal_id}, could not resolve Image via asset-delivery-api")

    ASSETS_JSON.write_text(json.dumps(assets_json, indent=2) + "\n", encoding="utf-8")
    print(f"[DONE] Updated {ASSETS_JSON}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--chapter1", required=True, type=Path)
    parser.add_argument("--chapter2", required=True, type=Path)
    parser.add_argument("--lock", required=True, type=Path)
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    ch1_out = process_chapter_art(args.chapter1, OUT_DIR / "chapter1_demon_shop.png")
    ch2_out = process_chapter_art(args.chapter2, OUT_DIR / "chapter2_locked_shadow.png")
    lock_out = cutout_lock_icon(args.lock, OUT_DIR / "chapter_lock_icon.png")
    print(f"[PREP] {ch1_out}")
    print(f"[PREP] {ch2_out}")
    print(f"[PREP] {lock_out}")

    if not args.prepare_only:
        specs = [
            (
                "chapter1_demon_shop",
                ch1_out,
                "DemonShop_Lobby_Chapter1_v1",
                "Lobby CreateTeamWindow Chapter 1 dark cyberpunk demon shop illustration",
            ),
            (
                "chapter2_locked_shadow",
                ch2_out,
                "DemonShop_Lobby_Chapter2_Locked_v1",
                "Lobby CreateTeamWindow Chapter 2 locked shadow demon silhouette illustration",
            ),
            (
                "chapter_lock_icon",
                lock_out,
                "DemonShop_Lobby_ChapterLockIcon_v1",
                "Lobby CreateTeamWindow golden padlock icon (transparent background)",
            ),
        ]
        upload_assets(specs, args.api_key_env)


if __name__ == "__main__":
    main()
