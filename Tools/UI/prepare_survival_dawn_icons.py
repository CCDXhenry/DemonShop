"""Generate vector anti-aliased Survival 7 Days dawn banner icons and upload to Roblox Open Cloud."""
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
OUT_DIR = ROOT / "Assets" / "UI" / "Horror"
ASSETS_JSON = ROOT / "Assets" / "UI" / "horror_ui_assets.json"
UPLOAD_MANIFEST = OUT_DIR / "survival_dawn_icons_upload_manifest.json"
PREVIEW_PATH = Path(
    r"C:\Users\herong\.gemini\antigravity\brain\66a8b468-6c11-48fd-930f-b5ecce64832f\scratch\survival_dawn_icons_preview.png"
)

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"


def render_sunrise_icon(width: int = 512, height: int = 256) -> Image.Image:
    """Render golden rising sun semicircle with horizon glow and sharp radiating rays."""
    ss = 4
    w, h = width * ss, height * ss
    cx = w * 0.5
    hy = h * 0.80  # Horizon Y

    # Coordinate grid in supersampled space
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = xx - cx
    dy = yy - hy
    dist = np.sqrt(dx * dx + dy * dy)

    canvas = np.zeros((h, w, 4), dtype=np.float32)

    # 1. Soft radial golden glow behind the sun (above horizon mostly, fading smoothly below)
    glow_r = h * 0.56
    glow_falloff = np.exp(-((dist / glow_r) ** 2) * 2.6)
    # Taper below horizon and near texture edges to avoid any clipping
    edge_pad_x = np.clip(np.minimum(xx, w - xx) / (w * 0.10), 0.0, 1.0)
    edge_pad_y = np.clip(np.minimum(yy, h - yy) / (h * 0.12), 0.0, 1.0)
    below_fade = np.where(dy > 0, np.exp(-((dy / (h * 0.10)) ** 2)), 1.0)
    glow_alpha = np.clip(glow_falloff * below_fade * edge_pad_x * edge_pad_y * 0.62, 0.0, 1.0)
    canvas[:, :, 0] = 255.0
    canvas[:, :, 1] = 205.0
    canvas[:, :, 2] = 75.0
    canvas[:, :, 3] = glow_alpha * 255.0

    img = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), mode="RGBA")

    # 2. Sharp radiating sunbeams (9 symmetrical rays fanning -76° to +76° from vertical up)
    rays_layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    rays_draw = ImageDraw.Draw(rays_layer)
    sun_r = h * 0.34
    ray_inner_r = sun_r * 1.12
    ray_outer_r = h * 0.72
    num_rays = 9
    half_span = math.radians(76.0)
    for i in range(num_rays):
        t = (i / (num_rays - 1)) * 2.0 - 1.0  # -1..1
        angle = -math.pi / 2.0 + t * half_span
        # Center ray slightly longer, side rays slightly tapered
        len_scale = 1.0 - 0.14 * abs(t)
        r_out = ray_inner_r + (ray_outer_r - ray_inner_r) * len_scale
        base_half_ang = math.radians(4.2 - 0.6 * abs(t))

        tip_x = cx + math.cos(angle) * r_out
        tip_y = hy + math.sin(angle) * r_out
        left_x = cx + math.cos(angle - base_half_ang) * ray_inner_r
        left_y = hy + math.sin(angle - base_half_ang) * ray_inner_r
        right_x = cx + math.cos(angle + base_half_ang) * ray_inner_r
        right_y = hy + math.sin(angle + base_half_ang) * ray_inner_r
        rays_draw.polygon(
            [(left_x, left_y), (tip_x, tip_y), (right_x, right_y)],
            fill=(255, 228, 120, 252),
        )

    # Fade rays smoothly toward tips using radial mask
    rays_arr = np.array(rays_layer, dtype=np.float32)
    ray_fade = np.clip((ray_outer_r - dist) / (ray_outer_r - ray_inner_r * 0.8), 0.15, 1.0)
    rays_arr[:, :, 3] *= np.where(dy <= 0, ray_fade, 0.0)
    rays_img = Image.fromarray(np.clip(rays_arr, 0, 255).astype(np.uint8), mode="RGBA")
    img = Image.alpha_composite(img, rays_img)

    # 3. Sun semicircle dome with warm golden gradient
    sun_layer = np.zeros((h, w, 4), dtype=np.float32)
    in_dome = (dy <= 0) & (dist <= sun_r)
    # Anti-aliased edge
    edge_alpha = np.clip((sun_r - dist) / 2.5 + 0.5, 0.0, 1.0) * np.clip((-dy) / 2.5 + 0.5, 0.0, 1.0)
    rad_t = np.clip(dist / sun_r, 0.0, 1.0)
    # Bright cream-gold core (#FFF5C8) -> rich gold (#FFD242) -> warm amber rim (#E89E1E)
    r_col = 255.0 - 15.0 * (rad_t ** 2.2)
    g_col = 245.0 - 52.0 * (rad_t ** 1.4)
    b_col = 200.0 - 150.0 * (rad_t ** 1.1)
    sun_layer[:, :, 0] = r_col
    sun_layer[:, :, 1] = g_col
    sun_layer[:, :, 2] = b_col
    sun_layer[:, :, 3] = np.where(dist <= sun_r + 3.0, edge_alpha * 255.0, 0.0)
    sun_img = Image.fromarray(np.clip(sun_layer, 0, 255).astype(np.uint8), mode="RGBA")
    img = Image.alpha_composite(img, sun_img)

    # 4. Glowing golden horizon bar tapering to both ends
    bar_layer = np.zeros((h, w, 4), dtype=np.float32)
    bar_half_w = w * 0.42
    bar_half_h = h * 0.015
    x_norm = np.clip(np.abs(dx) / bar_half_w, 0.0, 1.0)
    bar_x_alpha = np.clip(1.0 - (x_norm ** 2.4), 0.0, 1.0)
    bar_y_alpha = np.exp(-((dy / bar_half_h) ** 2))
    bar_core = np.clip(bar_x_alpha * bar_y_alpha, 0.0, 1.0)
    bar_layer[:, :, 0] = 255.0
    bar_layer[:, :, 1] = 235.0
    bar_layer[:, :, 2] = 155.0
    bar_layer[:, :, 3] = bar_core * 255.0
    bar_img = Image.fromarray(np.clip(bar_layer, 0, 255).astype(np.uint8), mode="RGBA")
    img = Image.alpha_composite(img, bar_img)

    return img.resize((width, height), Image.Resampling.LANCZOS)


def diamond_sdf(xx: np.ndarray, yy: np.ndarray, cx: float, cy: float, radius: float) -> np.ndarray:
    """Exact Euclidean distance to the boundary of a 45-degree square diamond (negative inside)."""
    dx = np.abs(xx - cx)
    dy = np.abs(yy - cy)
    # Rotate 45 degrees: u = (dx + dy)/sqrt(2), v = |dx - dy|/sqrt(2)
    inv_sqrt2 = 1.0 / math.sqrt(2.0)
    half_side = radius * inv_sqrt2
    px = (dx + dy) * inv_sqrt2
    py = np.abs(dx - dy) * inv_sqrt2
    qx = px - half_side
    qy = py - half_side
    outside = np.sqrt(np.maximum(qx, 0.0) ** 2 + np.maximum(qy, 0.0) ** 2)
    inside = np.minimum(np.maximum(qx, qy), 0.0)
    return outside + inside


def render_diamond_filled(size: int = 256) -> Image.Image:
    """Render warm solid golden diamond with subtle outer glow and bright bevel rim."""
    ss = 4
    s = size * ss
    c = s * 0.5
    r = s * 0.34
    yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
    sdf = diamond_sdf(xx, yy, c, c, r)

    out = np.zeros((s, s, 4), dtype=np.float32)

    # Subtle outer golden glow
    glow = np.exp(-((np.maximum(sdf, 0.0) / (s * 0.065)) ** 2)) * 0.42
    # Solid diamond body with soft AA edge
    body_alpha = np.clip(0.5 - sdf / 2.5, 0.0, 1.0)

    # Vertical + radial warm gold shading inside
    ny = np.clip((yy - c) / r, -1.0, 1.0)
    nx = np.clip(np.abs(xx - c) / r, 0.0, 1.0)
    # Top-center bright gold (#FFE578) -> mid (#F5B82E) -> bottom (#DC8E14)
    t_vert = (ny + 1.0) * 0.5
    body_r = 255.0 - 30.0 * t_vert
    body_g = 232.0 - 82.0 * t_vert
    body_b = 128.0 - 102.0 * t_vert

    # Crisp inner bevel highlight near edge
    bevel = np.exp(-(((sdf + s * 0.012) / (s * 0.014)) ** 2)) * body_alpha
    body_r = np.clip(body_r + bevel * 30.0, 0, 255)
    body_g = np.clip(body_g + bevel * 40.0, 0, 255)
    body_b = np.clip(body_b + bevel * 60.0, 0, 255)

    alpha = np.maximum(body_alpha, glow)
    mix = body_alpha / np.maximum(alpha, 1e-5)
    out[:, :, 0] = mix * body_r + (1.0 - mix) * 255.0
    out[:, :, 1] = mix * body_g + (1.0 - mix) * 195.0
    out[:, :, 2] = mix * body_b + (1.0 - mix) * 60.0
    out[:, :, 3] = np.clip(alpha * 255.0, 0.0, 255.0)

    return Image.fromarray(out.astype(np.uint8), mode="RGBA").resize((size, size), Image.Resampling.LANCZOS)


def render_diamond_active(size: int = 256) -> Image.Image:
    """Render glowing active diamond with radiant white-gold core and intense golden halo."""
    ss = 4
    s = size * ss
    c = s * 0.5
    r = s * 0.30
    yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
    sdf = diamond_sdf(xx, yy, c, c, r)

    out = np.zeros((s, s, 4), dtype=np.float32)

    # Rich outer bloom matching concept image, smoothly fading before canvas edge
    bloom1 = np.exp(-((np.maximum(sdf, 0.0) / (s * 0.105)) ** 2)) * 0.72
    bloom2 = np.exp(-((np.maximum(sdf, 0.0) / (s * 0.048)) ** 2)) * 0.92
    radial_dist = np.sqrt((xx - c) ** 2 + (yy - c) ** 2)
    edge_fade = np.clip((s * 0.48 - radial_dist) / (s * 0.09), 0.0, 1.0)
    glow_alpha = np.clip(np.maximum(bloom1, bloom2) * edge_fade, 0.0, 1.0)

    # Bright golden border + white-hot core
    body_alpha = np.clip(0.5 - sdf / 2.5, 0.0, 1.0)
    # Core distance inside (0 at rim, 1 at center)
    core_t = np.clip(-sdf / (r * 0.68), 0.0, 1.0)
    # White core (#FFFFFF) -> pale gold (#FFF0A6) -> vivid gold rim (#FFC42E)
    body_r = 255.0
    body_g = 196.0 + 59.0 * (core_t ** 0.75)
    body_b = 46.0 + 209.0 * (core_t ** 1.15)

    alpha = np.maximum(body_alpha, glow_alpha)
    mix = body_alpha / np.maximum(alpha, 1e-5)
    # Outer bloom color transitions from vivid gold near rim to warm amber farther out
    bloom_t = np.exp(-((np.maximum(sdf, 0.0) / (s * 0.07)) ** 2))
    glow_r = 255.0
    glow_g = 178.0 + 52.0 * bloom_t
    glow_b = 38.0 + 95.0 * bloom_t

    out[:, :, 0] = mix * body_r + (1.0 - mix) * glow_r
    out[:, :, 1] = mix * body_g + (1.0 - mix) * glow_g
    out[:, :, 2] = mix * body_b + (1.0 - mix) * glow_b
    out[:, :, 3] = np.clip(alpha * 255.0, 0.0, 255.0)

    return Image.fromarray(out.astype(np.uint8), mode="RGBA").resize((size, size), Image.Resampling.LANCZOS)


def render_diamond_empty(size: int = 256) -> Image.Image:
    """Render hollow golden-outlined diamond for upcoming days."""
    ss = 4
    s = size * ss
    c = s * 0.5
    r = s * 0.34
    half_thick = s * 0.028  # ~7px at 256 -> ~1.5px crisp outline at 34px
    yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
    sdf = diamond_sdf(xx, yy, c, c, r)

    out = np.zeros((s, s, 4), dtype=np.float32)

    # Distance from outline centerline
    ring_dist = np.abs(sdf + half_thick * 0.35) - half_thick
    ring_alpha = np.clip(0.5 - ring_dist / 2.2, 0.0, 1.0)
    # Subtle dark translucent interior so it reads cleanly over bright world highlights
    inside_alpha = np.clip(0.5 - (sdf + half_thick) / 2.5, 0.0, 1.0) * 0.35

    alpha = np.maximum(ring_alpha, inside_alpha)
    mix = ring_alpha / np.maximum(alpha, 1e-5)

    # Warm muted gold outline (#E8CA7A) + dark slate interior (#14101E)
    out[:, :, 0] = mix * 232.0 + (1.0 - mix) * 20.0
    out[:, :, 1] = mix * 202.0 + (1.0 - mix) * 16.0
    out[:, :, 2] = mix * 122.0 + (1.0 - mix) * 30.0
    out[:, :, 3] = np.clip(alpha * 255.0, 0.0, 255.0)

    return Image.fromarray(out.astype(np.uint8), mode="RGBA").resize((size, size), Image.Resampling.LANCZOS)


SPECS = [
    ("icon_dawn_sunrise", render_sunrise_icon, (512, 256), "DemonShop_HudIcon_DawnSunrise_v1", "Golden sunrise emblem for Survival 7 Days dawn banner"),
    ("icon_diamond_filled", render_diamond_filled, (256, 256), "DemonShop_HudIcon_DiamondFilled_v1", "Filled golden diamond for survived nights"),
    ("icon_diamond_active", render_diamond_active, (256, 256), "DemonShop_HudIcon_DiamondActive_v1", "Glowing active golden diamond for current day"),
    ("icon_diamond_empty", render_diamond_empty, (256, 256), "DemonShop_HudIcon_DiamondEmpty_v1", "Hollow golden diamond for upcoming days"),
]


def build_preview(outputs: dict[str, Path]) -> None:
    """Create a dark-backdrop visual preview simulating Day 3/7 banner composition."""
    canvas = Image.new("RGBA", (920, 320), (26, 22, 36, 255))
    # Simulate dark gradient backdrop
    backdrop = Image.new("RGBA", (864, 168), (0, 0, 0, 0))
    arr = np.zeros((168, 864, 4), dtype=np.uint8)
    xs = np.linspace(0.0, 1.0, 864)
    fade = np.clip(np.minimum(xs / 0.16, (1.0 - xs) / 0.16), 0.0, 1.0)
    arr[:, :, 0] = 16
    arr[:, :, 1] = 13
    arr[:, :, 2] = 22
    arr[:, :, 3] = (fade * 200).astype(np.uint8)
    backdrop = Image.fromarray(arr, mode="RGBA")
    canvas.paste(backdrop, (28, 92), backdrop)

    sunrise = Image.open(outputs["icon_dawn_sunrise"]).convert("RGBA").resize((128, 64), Image.Resampling.LANCZOS)
    canvas.paste(sunrise, (460 - 64, 52), sunrise)

    d_filled = Image.open(outputs["icon_diamond_filled"]).convert("RGBA").resize((36, 36), Image.Resampling.LANCZOS)
    d_active = Image.open(outputs["icon_diamond_active"]).convert("RGBA").resize((42, 42), Image.Resampling.LANCZOS)
    d_empty = Image.open(outputs["icon_diamond_empty"]).convert("RGBA").resize((36, 36), Image.Resampling.LANCZOS)

    for i in range(7):
        cx = 460 + (i - 3) * 48
        cy = 236
        if i < 2:
            canvas.paste(d_filled, (cx - 18, cy - 18), d_filled)
        elif i == 2:
            canvas.paste(d_active, (cx - 21, cy - 21), d_active)
        else:
            canvas.paste(d_empty, (cx - 18, cy - 18), d_empty)

    # Also show large 128px cutouts along the bottom/top corners? No, keep separate strip at bottom
    strip = Image.new("RGBA", (920, 150), (14, 11, 20, 255))
    s_sun = Image.open(outputs["icon_dawn_sunrise"]).convert("RGBA").resize((240, 120), Image.Resampling.LANCZOS)
    strip.paste(s_sun, (30, 15), s_sun)
    for idx, k in enumerate(["icon_diamond_filled", "icon_diamond_active", "icon_diamond_empty"]):
        im = Image.open(outputs[k]).convert("RGBA").resize((120, 120), Image.Resampling.LANCZOS)
        strip.paste(im, (340 + idx * 170, 15), im)

    combined = Image.new("RGBA", (920, 470), (20, 16, 28, 255))
    combined.paste(canvas, (0, 0))
    combined.paste(strip, (0, 320))
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    combined.save(PREVIEW_PATH, format="PNG")
    print(f"[PREVIEW] Saved -> {PREVIEW_PATH}")


def generate_icons() -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}
    for key, renderer, (w, h), _, _ in SPECS:
        img = renderer(w, h) if key == "icon_dawn_sunrise" else renderer(w)
        out_path = OUT_DIR / f"{key}.png"
        img.save(out_path, format="PNG")
        outputs[key] = out_path
        print(f"[GEN] {key} -> {out_path} ({img.size})")
    build_preview(outputs)
    return outputs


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


def resolve_image_id_from_decal(headers: dict[str, str], decal_id: str, poll_result: dict | None = None) -> str:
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

    # Fallback: query childOperations attached to the Decal upload operation (contains underlying Image asset ID)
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


def upload_icons(outputs: dict[str, Path], api_key_env: str) -> None:
    api_key = resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest = json.loads(UPLOAD_MANIFEST.read_text("utf-8")) if UPLOAD_MANIFEST.is_file() else {}
    assets_json = json.loads(ASSETS_JSON.read_text("utf-8")) if ASSETS_JSON.is_file() else {}

    for key, _, _, display_name, desc in SPECS:
        png_path = outputs[key]
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            uri = f"rbxassetid://{entry['imageAssetId']}"
            assets_json[key] = uri
            print(f"[SKIP] {key} unchanged -> {uri}")
            continue

        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("decalAssetId") and entry.get("result"):
            decal_id = str(entry["decalAssetId"])
            image_id = resolve_image_id_from_decal(headers, decal_id, entry["result"])
            if image_id:
                entry["imageAssetId"] = image_id
                manifest[key] = entry
                UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
                uri = f"rbxassetid://{image_id}"
                assets_json[key] = uri
                print(f"[OK] {key} (resumed): Decal={decal_id}, Image={uri}")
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
        image_id = resolve_image_id_from_decal(headers, decal_id, result)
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
            raise SystemExit(f"[ERR] {key}: Decal={decal_id}, could not resolve Image via asset-delivery-api")

    ASSETS_JSON.write_text(json.dumps(assets_json, indent=2) + "\n", encoding="utf-8")
    print(f"[DONE] Updated {ASSETS_JSON}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview-only", action="store_true", help="Only generate PNGs and preview without uploading")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    outputs = generate_icons()
    if not args.preview_only:
        upload_icons(outputs, args.api_key_env)


if __name__ == "__main__":
    main()
