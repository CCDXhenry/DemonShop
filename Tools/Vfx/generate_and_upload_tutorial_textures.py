"""Generate and idempotently upload Tutorial Guide VFX textures (PNG Decals) to Roblox Open Cloud."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import time
from pathlib import Path

import numpy as np
import requests
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
BASE_DIR = ROOT / "Assets/Vfx/TutorialGuide"
TEX_DIR = BASE_DIR / "textures"
MANIFEST = BASE_DIR / "upload_manifest.json"
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / max(1e-6, edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def save_rgba(filename: str, rgb: np.ndarray, alpha: np.ndarray) -> Path:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    a_clamped = np.clip(alpha, 0.0, 1.0)
    rgb_clamped = np.clip(rgb, 0.0, 1.0)
    rgba = np.zeros((rgb_clamped.shape[0], rgb_clamped.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = (rgb_clamped * 255.0 + 0.5).astype(np.uint8)
    rgba[..., 3] = (a_clamped * 255.0 + 0.5).astype(np.uint8)
    out = TEX_DIR / filename
    Image.fromarray(rgba, mode="RGBA").save(out)
    return out


def segment_sdf(px: np.ndarray, py: np.ndarray, ax: float, ay: float, bx: float, by: float) -> np.ndarray:
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    seg_len_sq = vx * vx + vy * vy
    t = np.clip((wx * vx + wy * vy) / max(1e-6, seg_len_sq), 0.0, 1.0)
    dx = px - (ax + t * vx)
    dy = py - (ay + t * vy)
    return np.sqrt(dx * dx + dy * dy)


def make_arrow_chevron() -> Path:
    """512x512 vertical-axis double glowing chevron pointing downward (+V, toward Attachment1)."""
    size = 512
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (x / (size - 1)) * 2.0 - 1.0  # -1..1 across Beam width
    v = y / (size - 1)                # 0..1 top -> bottom (+V)

    # Primary sleek forward chevron pointing to +V (tip at v=0.84)
    d_left = segment_sdf(u, v, -0.62, 0.40, 0.0, 0.84)
    d_right = segment_sdf(u, v, 0.62, 0.40, 0.0, 0.84)
    d_main = np.minimum(d_left, d_right)

    # Secondary trailing subtle chevron for extra depth (tip at v=0.46)
    d_left2 = segment_sdf(u, v, -0.46, 0.14, 0.0, 0.46)
    d_right2 = segment_sdf(u, v, 0.46, 0.14, 0.0, 0.46)
    d_sub = np.minimum(d_left2, d_right2)

    main_core = 1.0 - smoothstep(0.032, 0.068, d_main)
    main_glow = 0.72 * np.exp(-(d_main ** 2) / 0.012)

    sub_core = 0.62 * (1.0 - smoothstep(0.020, 0.048, d_sub))
    sub_glow = 0.42 * np.exp(-(d_sub ** 2) / 0.008)

    # Fade cleanly near left/right beam width edges (|u| -> 1)
    edge_mask = 1.0 - smoothstep(0.76, 0.96, np.abs(u))
    alpha = np.clip(np.maximum(main_core, main_glow) + 0.75 * np.maximum(sub_core, sub_glow), 0.0, 1.0) * edge_mask

    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("tutorial_arrow_chevron.png", rgb, alpha)


def make_path_glow() -> Path:
    """512x512 tileable soft floor energy ribbon rotated for Beam length along V and width across U."""
    size = 512
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (x / (size - 1)) * 2.0 - 1.0
    v = y / (size - 1)

    # Tileable subtle shimmer along V
    shimmer = 0.88 + 0.12 * np.sin(v * math.pi * 4.0)
    spine = 0.85 * np.exp(-(u ** 2) / 0.14)
    bloom = 0.35 * np.exp(-(u ** 2) / 0.44)
    rails = 0.52 * np.exp(-((np.abs(u) - 0.64) ** 2) / 0.014)
    edge_mask = 1.0 - smoothstep(0.78, 0.98, np.abs(u))

    alpha = np.clip((spine + bloom + rails) * shimmer, 0.0, 1.0) * edge_mask
    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("tutorial_path_glow.png", rgb, alpha)


def make_target_ring() -> Path:
    """512x512 arcane neon target ring with segmented outer rune arcs, 4 diamonds, and soft center glow."""
    size = 512
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    cx = (x / (size - 1)) * 2.0 - 1.0
    cy = (y / (size - 1)) * 2.0 - 1.0
    r = np.sqrt(cx * cx + cy * cy)
    theta = np.arctan2(cy, cx)  # -pi..pi

    # Outer segmented ring (8 glowing arcs)
    outer_dist = np.abs(r - 0.80)
    arc_wave = np.cos(theta * 4.0)  # 8 peaks/valleys? cos(4*theta) has 4 lobes -> use cos(8*theta) or 4 quadrants
    arc_mask = smoothstep(-0.25, 0.20, np.cos(theta * 4.0 + math.pi * 0.25))
    # Also add 8 fine ticks using abs(cos(4*theta))
    outer_core = (1.0 - smoothstep(0.018, 0.040, outer_dist)) * (0.35 + 0.65 * arc_mask)
    outer_glow = 0.55 * np.exp(-(outer_dist ** 2) / 0.0055) * (0.4 + 0.6 * arc_mask)

    # Inner continuous bright ring
    inner_dist = np.abs(r - 0.58)
    inner_core = 1.0 - smoothstep(0.016, 0.036, inner_dist)
    inner_glow = 0.65 * np.exp(-(inner_dist ** 2) / 0.0045)

    # 4 cardinal diamond anchors at r = 0.70 (0, 90, 180, 270 deg)
    diamond_alpha = np.zeros_like(r)
    for k in range(4):
        ang = k * (math.pi * 0.5)
        ax, ay = 0.70 * math.cos(ang), 0.70 * math.sin(ang)
        # Rotate local offset along radial direction
        dx = cx - ax
        dy = cy - ay
        lx = dx * math.cos(ang) + dy * math.sin(ang)
        ly = -dx * math.sin(ang) + dy * math.cos(ang)
        d_man = np.abs(lx) * 0.9 + np.abs(ly) * 1.25
        diamond_alpha = np.maximum(diamond_alpha, 1.0 - smoothstep(0.055, 0.085, d_man))

    # Subtle inner focal ring at r = 0.24
    focus_dist = np.abs(r - 0.24)
    focus_ring = 0.45 * (1.0 - smoothstep(0.012, 0.030, focus_dist)) + 0.25 * np.exp(-(r ** 2) / 0.14)

    # Clean radial outer boundary fade so decal never hits square edge
    radial_mask = 1.0 - smoothstep(0.88, 0.98, r)
    alpha = np.clip(
        np.maximum(outer_core, outer_glow)
        + np.maximum(inner_core, inner_glow)
        + diamond_alpha
        + focus_ring,
        0.0,
        1.0,
    ) * radial_mask

    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("tutorial_target_ring.png", rgb, alpha)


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
    parser.add_argument("--generate-only", action="store_true")
    args = parser.parse_args()

    assets = [
        ("tutorial_arrow_chevron", make_arrow_chevron(), "DemonShop_TutorialArrowChevron_v2", "Tutorial guide forward (+V) glowing chevron beam texture"),
        ("tutorial_path_glow", make_path_glow(), "DemonShop_TutorialPathGlow_v2", "Tutorial guide soft glowing floor ribbon beam texture"),
        ("tutorial_target_ring", make_target_ring(), "DemonShop_TutorialTargetRing_v1", "Tutorial guide arcane neon floor target ring decal texture"),
    ]
    print(f"[GEN] Generated {len(assets)} textures in {TEX_DIR}")
    if args.generate_only:
        return

    api_key = resolve_api_key(args.api_key_env)
    headers = {"x-api-key": api_key}
    state = json.loads(MANIFEST.read_text("utf-8")) if MANIFEST.is_file() else {}

    for key, file_path, display_name, desc in assets:
        digest = hashlib.sha256(file_path.read_bytes()).hexdigest()
        entry = state.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("assetId"):
            print(f"[SKIP] {key} unchanged, assetId={entry['assetId']}")
            continue

        if not (isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("operation")):
            payload = {
                "assetType": "Decal",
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
                        "fileContent": (file_path.name, f, "image/png"),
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
            state[key] = entry
            MANIFEST.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")

        result = poll_operation(headers, entry["operation"])
        asset_id = str(result.get("response", {}).get("assetId", ""))
        assert asset_id.isdigit(), f"Missing assetId in {result}"
        entry["assetId"] = asset_id
        entry["result"] = result
        state[key] = entry
        MANIFEST.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
        print(f"[OK] {key} -> Decal assetId={asset_id}")


if __name__ == "__main__":
    main()
