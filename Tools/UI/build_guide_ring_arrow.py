"""Generate and optionally upload the 256x256 pure-white outer guide ring arrow PNG."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import time
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
import requests

ROOT = Path(__file__).resolve().parents[2]
HORROR_UI_DIR = ROOT / "Assets" / "UI" / "Horror"
ASSETS_JSON = ROOT / "Assets" / "UI" / "horror_ui_assets.json"
MANIFEST_PATH = HORROR_UI_DIR / "guide_ring_arrow_manifest.json"
OUT_PNG = HORROR_UI_DIR / "icon_guide_ring_arrow.png"
PREVIEW_PNG = ROOT / ".cache" / "nightfilm" / "guide_ring_preview.png"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"
ASSET_KEY = "icon_guide_ring_arrow"
DISPLAY_NAME = "DemonShop_GuideRingArrow_v1"
DESCRIPTION = "Pure white tintable outer neon ring with top directional pointer arrow"


def build_ring_arrow_png() -> Path:
    """Draw a perfectly centered 1024x1024 white ring + 12-o'clock sharp arrow, downsample to 256x256."""
    s = 1024
    c = s / 2.0  # 512.0 exact center for zero-wobble 360-deg rotation

    # Outer ring geometry (matches 76px inner badge inside 128px container: 76/128 = 0.593 -> R_badge ≈ 304)
    # Give clear radial gap outside the 76px badge so the glowing ring and tall sharp pointer pop at both 128px and 80px.
    r_outer = 362.0
    ring_w = 24.0
    r_inner = r_outer - ring_w

    # Smooth ring + crisp pointer chevron fused seamlessly at 12 o'clock (0 deg, straight UP).
    core = Image.new("L", (s, s), 0)
    draw = ImageDraw.Draw(core)

    # Ring
    draw.ellipse((c - r_outer, c - r_outer, c + r_outer, c + r_outer), fill=255)
    draw.ellipse((c - r_inner, c - r_inner, c + r_inner, c + r_inner), fill=0)

    # Tall sharp directional arrow seamlessly curving onto the ring edge
    tip_y = 32.0
    wing_half_x = 128.0
    wing_base_y = c - math.sqrt(max(1.0, r_outer * r_outer - wing_half_x * wing_half_x)) + 10.0
    notch_y = c - r_outer + 18.0
    arrow_poly = [
        (c, tip_y),
        (c + wing_half_x, wing_base_y),
        (c, notch_y),
        (c - wing_half_x, wing_base_y),
    ]
    draw.polygon(arrow_poly, fill=255)

    # Re-punch exact inner circle so the arrow base NEVER protrudes inward into the badge area
    draw.ellipse((c - r_inner, c - r_inner, c + r_inner, c + r_inner), fill=0)

    shape_img = core

    # Add dual-layer neon glow halo (all RGB stays pure white 255 so ImageColor3 tints cleanly!)
    glow_tight = shape_img.filter(ImageFilter.GaussianBlur(radius=14.0))
    glow_wide = shape_img.filter(ImageFilter.GaussianBlur(radius=34.0))

    a_core = np.array(shape_img, dtype=np.float32) / 255.0
    a_tight = np.array(glow_tight, dtype=np.float32) / 255.0
    a_wide = np.array(glow_wide, dtype=np.float32) / 255.0

    # Composite alpha cleanly; clamp corners to transparent
    alpha = np.clip(a_core * 1.0 + a_tight * 0.58 + a_wide * 0.34, 0.0, 1.0)
    # Soft circular fade near image border (r > 482) so no hard square glow edge appears when rotated
    yy, xx = np.mgrid[0:s, 0:s]
    dist = np.sqrt((xx - c) ** 2 + (yy - c) ** 2)
    border_fade = np.clip((502.0 - dist) / 28.0, 0.0, 1.0)
    alpha *= border_fade

    rgba = np.zeros((s, s, 4), dtype=np.uint8)
    rgba[:, :, :3] = 255
    rgba[:, :, 3] = np.round(alpha * 255.0).astype(np.uint8)

    out_img = Image.fromarray(rgba, mode="RGBA").resize((256, 256), Image.Resampling.LANCZOS)
    HORROR_UI_DIR.mkdir(parents=True, exist_ok=True)
    out_img.save(OUT_PNG, format="PNG")
    print(f"[GEN] Saved {OUT_PNG} ({out_img.size})")

    build_preview(out_img)
    return OUT_PNG


def tint_image(base: Image.Image, rgb: tuple[int, int, int]) -> Image.Image:
    arr = np.array(base.convert("RGBA"), dtype=np.float32)
    arr[:, :, 0] = arr[:, :, 0] * (rgb[0] / 255.0)
    arr[:, :, 1] = arr[:, :, 1] * (rgb[1] / 255.0)
    arr[:, :, 2] = arr[:, :, 2] * (rgb[2] / 255.0)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGBA")


def build_preview(ring_img: Image.Image) -> None:
    """Preview all 4 basement event icons with rotated outer arrow ring at 128px and 80px scales."""
    PREVIEW_PNG.parent.mkdir(parents=True, exist_ok=True)
    specs = [
        ("icon_event_wall_ritual.png", (245, 85, 115), 0),
        ("icon_event_monster_egg.png", (255, 95, 195), -45),
        ("icon_event_monster_b.png", (255, 70, 95), 90),
        ("icon_event_monster_c.png", (255, 82, 130), 150),
    ]
    canvas = Image.new("RGBA", (820, 320), (24, 18, 36, 255))
    draw = ImageDraw.Draw(canvas)

    # Row 1: 128px off-screen with rotated outer arrow ring
    for i, (fname, rgb, deg) in enumerate(specs):
        cx = 110 + i * 200
        cy = 96
        tinted = tint_image(ring_img, rgb).resize((128, 128), Image.Resampling.BICUBIC)
        rotated = tinted.rotate(-deg, resample=Image.Resampling.BICUBIC)
        canvas.alpha_composite(rotated, (cx - 64, cy - 64))
        br = 38
        draw.ellipse((cx - br, cy - br, cx + br, cy + br), fill=(10, 7, 16, 214), outline=rgb + (180,), width=3)
        icon = Image.open(HORROR_UI_DIR / fname).convert("RGBA").resize((56, 56), Image.Resampling.LANCZOS)
        canvas.alpha_composite(icon, (cx - 28, cy - 28))

    # Row 2: 80px on-screen (outer arrow hidden, clean circular badge) + 80px off-screen
    for i, (fname, rgb, deg) in enumerate(specs):
        cx = 110 + i * 200
        cy = 240
        br = 28
        if i % 2 == 0:
            # On-screen: no outer arrow
            draw.ellipse((cx - br, cy - br, cx + br, cy + br), fill=(10, 7, 16, 214), outline=rgb + (235,), width=3)
        else:
            tinted = tint_image(ring_img, rgb).resize((80, 80), Image.Resampling.BICUBIC)
            rotated = tinted.rotate(-deg, resample=Image.Resampling.BICUBIC)
            canvas.alpha_composite(rotated, (cx - 40, cy - 40))
            draw.ellipse((cx - br, cy - br, cx + br, cy + br), fill=(10, 7, 16, 214), outline=rgb + (165,), width=2)
        icon = Image.open(HORROR_UI_DIR / fname).convert("RGBA").resize((40, 40), Image.Resampling.LANCZOS)
        canvas.alpha_composite(icon, (cx - 20, cy - 20))

    canvas.save(PREVIEW_PNG, format="PNG")
    print(f"[PREVIEW] Saved {PREVIEW_PNG}")


def resolve_api_key(preferred_env: str) -> str:
    for env_name in (preferred_env, "SIXCUBE_ROBLOX_OPENCLOUD_KEY", "ROBLOX_API_KEY"):
        val = os.environ.get(env_name)
        if val:
            return val
    raise SystemExit(f"Missing Open Cloud API key in {preferred_env}")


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
        dl = requests.get(f"{API_BASE}/asset-delivery-api/v1/assetId/{decal_id}", headers=headers, timeout=30)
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


def upload_ring_arrow(png_path: Path, api_key_env: str) -> str:
    api_key = resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest = json.loads(MANIFEST_PATH.read_text("utf-8")) if MANIFEST_PATH.is_file() else {}
    assets_json = json.loads(ASSETS_JSON.read_text("utf-8")) if ASSETS_JSON.is_file() else {}

    digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
    entry = manifest.get(ASSET_KEY)
    if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
        uri = f"rbxassetid://{entry['imageAssetId']}"
        assets_json[ASSET_KEY] = uri
        ASSETS_JSON.write_text(json.dumps(assets_json, indent=2) + "\n", encoding="utf-8")
        print(f"[SKIP] {ASSET_KEY} unchanged -> {uri}")
        return uri

    if not (isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("operation")):
        payload = {
            "assetType": "Decal",
            "displayName": DISPLAY_NAME,
            "description": DESCRIPTION,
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
            raise SystemExit(f"Upload failed: HTTP {resp.status_code} {resp.text[:800]}")
        entry = {
            "sha256": digest,
            "groupId": GROUP_ID,
            "assetType": "Decal",
            "operation": resp.json()["path"],
        }
        manifest[ASSET_KEY] = entry
        MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    result = poll_operation(headers, entry["operation"])
    decal_id = str(result.get("response", {}).get("assetId") or result.get("path", "").split("/")[-1])
    assert decal_id.isdigit(), f"Missing decalId in {result}"
    image_id = resolve_image_id_from_decal(headers, decal_id)
    entry["decalAssetId"] = decal_id
    entry["imageAssetId"] = image_id
    entry["result"] = result
    manifest[ASSET_KEY] = entry
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    if not image_id:
        raise RuntimeError(f"Uploaded Decal={decal_id} but failed to resolve Image ID")
    uri = f"rbxassetid://{image_id}"
    assets_json[ASSET_KEY] = uri
    ASSETS_JSON.write_text(json.dumps(assets_json, indent=2) + "\n", encoding="utf-8")
    print(f"[OK] {ASSET_KEY}: Decal={decal_id}, Image={uri}")
    return uri


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generate-only", action="store_true")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    png_path = build_ring_arrow_png()
    if not args.generate_only:
        upload_ring_arrow(png_path, args.api_key_env)


if __name__ == "__main__":
    main()
