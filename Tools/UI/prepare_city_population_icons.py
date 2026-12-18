"""Generate vector anti-aliased City Population UI icons and upload to Roblox Open Cloud."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import time
import numpy as np
from PIL import Image, ImageDraw
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "Horror"
ASSETS_JSON = ROOT / "Assets" / "UI" / "horror_ui_assets.json"
UPLOAD_MANIFEST = OUT_DIR / "city_population_icons_upload_manifest.json"
PREVIEW_PATH = Path(
    r"C:\Users\herong\.gemini\antigravity\brain\13779505-72e9-4f14-92b4-fd2209d2d5e8\scratch\city_population_icons_preview.png"
)

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"


def _sdf_circle(xx: np.ndarray, yy: np.ndarray, cx: float, cy: float, r: float) -> np.ndarray:
    return np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) - r


def _sdf_capsule_h(
    xx: np.ndarray, yy: np.ndarray, x0: float, x1: float, cy: float, r: float
) -> np.ndarray:
    px = np.clip(xx, x0, x1)
    return np.sqrt((xx - px) ** 2 + (yy - cy) ** 2) - r


def _sdf_rounded_rect(
    xx: np.ndarray, yy: np.ndarray, cx: float, cy: float, hw: float, hh: float, r: float
) -> np.ndarray:
    qx = np.abs(xx - cx) - (hw - r)
    qy = np.abs(yy - cy) - (hh - r)
    outside = np.sqrt(np.maximum(qx, 0.0) ** 2 + np.maximum(qy, 0.0) ** 2)
    inside = np.minimum(np.maximum(qx, qy), 0.0)
    return outside + inside - r


def _person_sdf(
    xx: np.ndarray,
    yy: np.ndarray,
    cx: float,
    head_y: float,
    head_r: float,
    shoulder_y: float,
    torso_hw: float,
    bottom_y: float,
) -> np.ndarray:
    """Smooth bust silhouette (head + neck + rounded shoulders + flat bottom)."""
    head = _sdf_circle(xx, yy, cx, head_y, head_r)

    # Rounded shoulders + torso block clipped cleanly at bottom_y
    torso_cy = (shoulder_y + bottom_y) * 0.5
    torso_hh = (bottom_y - shoulder_y) * 0.5
    corner_r = torso_hw * 0.62
    shoulders = _sdf_rounded_rect(xx, yy, cx, torso_cy + corner_r * 0.12, torso_hw, torso_hh + corner_r * 0.12, corner_r)

    # Flat bottom trim
    bottom_cut = yy - bottom_y
    body = np.maximum(shoulders, bottom_cut)

    # Subtle neck bridge connecting head and shoulders
    neck_hw = head_r * 0.52
    neck_cy = (head_y + head_r * 0.55 + shoulder_y) * 0.5
    neck_hh = max(2.0, (shoulder_y - head_y) * 0.5)
    neck = _sdf_rounded_rect(xx, yy, cx, neck_cy, neck_hw, neck_hh, neck_hw * 0.45)

    return np.minimum(head, np.minimum(body, neck))


def render_city_population_icon(width: int = 256, height: int = 256) -> Image.Image:
    """Render golden 3-person silhouette matching the city population HUD reference."""
    ss = 4
    w, h = width * ss, height * ss
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)

    cx = w * 0.5
    bottom_y = h * 0.77

    # Center person (foreground, larger & taller)
    center_sdf = _person_sdf(
        xx,
        yy,
        cx=cx,
        head_y=h * 0.34,
        head_r=h * 0.122,
        shoulder_y=h * 0.50,
        torso_hw=h * 0.215,
        bottom_y=bottom_y,
    )

    # Side persons (background, slightly smaller & tucked behind with crisp gap)
    side_dx = w * 0.265
    left_sdf = _person_sdf(
        xx,
        yy,
        cx=cx - side_dx,
        head_y=h * 0.415,
        head_r=h * 0.095,
        shoulder_y=h * 0.545,
        torso_hw=h * 0.155,
        bottom_y=bottom_y - h * 0.012,
    )
    right_sdf = _person_sdf(
        xx,
        yy,
        cx=cx + side_dx,
        head_y=h * 0.415,
        head_r=h * 0.095,
        shoulder_y=h * 0.545,
        torso_hw=h * 0.155,
        bottom_y=bottom_y - h * 0.012,
    )

    # Carve a crisp separation gap around the foreground center silhouette
    gap_px = h * 0.022
    side_sdf = np.minimum(left_sdf, right_sdf)
    side_masked_sdf = np.maximum(side_sdf, -(center_sdf - gap_px))

    combined_sdf = np.minimum(center_sdf, side_masked_sdf)

    # Smooth anti-aliased alpha
    aa_px = 2.4
    body_alpha = np.clip(0.5 - combined_sdf / aa_px, 0.0, 1.0)

    # Subtle warm golden outer glow (very soft so icon stays crisp, clean bottom)
    glow_alpha = np.exp(-((np.maximum(combined_sdf, 0.0) / (h * 0.036)) ** 2)) * 0.18
    below_fade = np.where(yy > bottom_y, np.exp(-(((yy - bottom_y) / (h * 0.014)) ** 2)), 1.0)
    edge_pad_x = np.clip(np.minimum(xx, w - xx) / (w * 0.08), 0.0, 1.0)
    edge_pad_y = np.clip(np.minimum(yy, h - yy) / (h * 0.08), 0.0, 1.0)
    glow_alpha *= edge_pad_x * edge_pad_y * below_fade

    # Warm gold vertical gradient (#FFF1A8 -> #F4C438 -> #D99B1E)
    y_min = h * 0.21
    y_max = bottom_y
    t_v = np.clip((yy - y_min) / (y_max - y_min), 0.0, 1.0)
    # Two-stop linear blend
    r_top, g_top, b_top = 255.0, 241.0, 168.0
    r_mid, g_mid, b_mid = 244.0, 196.0, 56.0
    r_bot, g_bot, b_bot = 217.0, 155.0, 30.0

    t1 = np.clip(t_v / 0.52, 0.0, 1.0)
    t2 = np.clip((t_v - 0.52) / 0.48, 0.0, 1.0)
    body_r = np.where(t_v <= 0.52, r_top + (r_mid - r_top) * t1, r_mid + (r_bot - r_mid) * t2)
    body_g = np.where(t_v <= 0.52, g_top + (g_mid - g_top) * t1, g_mid + (g_bot - g_mid) * t2)
    body_b = np.where(t_v <= 0.52, b_top + (b_mid - b_top) * t1, b_mid + (b_bot - b_mid) * t2)

    # Subtle specular rim near upper inner edge
    inner_rim = np.exp(-(((combined_sdf + h * 0.008) / (h * 0.010)) ** 2)) * body_alpha
    top_weight = np.clip(1.0 - t_v * 1.1, 0.0, 1.0)
    body_r = np.clip(body_r + inner_rim * top_weight * 18.0, 0, 255)
    body_g = np.clip(body_g + inner_rim * top_weight * 22.0, 0, 255)
    body_b = np.clip(body_b + inner_rim * top_weight * 32.0, 0, 255)

    # Slightly dim background side figures by ~8% for subtle depth separation
    is_side = (side_masked_sdf < center_sdf).astype(np.float32)
    depth_shade = 1.0 - 0.08 * is_side
    body_r *= depth_shade
    body_g *= depth_shade
    body_b *= depth_shade

    total_alpha = np.maximum(body_alpha, glow_alpha)
    mix = body_alpha / np.maximum(total_alpha, 1e-5)

    out = np.zeros((h, w, 4), dtype=np.float32)
    out[:, :, 0] = mix * body_r + (1.0 - mix) * 250.0
    out[:, :, 1] = mix * body_g + (1.0 - mix) * 204.0
    out[:, :, 2] = mix * body_b + (1.0 - mix) * 72.0
    out[:, :, 3] = np.clip(total_alpha * 255.0, 0.0, 255.0)

    return Image.fromarray(out.astype(np.uint8), mode="RGBA").resize((width, height), Image.Resampling.LANCZOS)


def render_backdrop_glow(width: int = 512, height: int = 256) -> Image.Image:
    """Render softly feathered elliptical dark backdrop with zero hard edges."""
    yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
    nx = (xx - width * 0.5) / (width * 0.36)
    ny = (yy - height * 0.5) / (height * 0.34)
    r2 = nx * nx + ny * ny

    # Smooth elliptical Gaussian falloff (wider flat-ish center plateau for number + diamonds legibility)
    gauss = np.exp(-((r2) ** 1.15) * 1.15)
    # Taper cleanly to 0 near borders so there is never a rectangular edge
    pad_x = np.clip(np.minimum(xx, width - 1 - xx) / (width * 0.14), 0.0, 1.0)
    pad_y = np.clip(np.minimum(yy, height - 1 - yy) / (height * 0.16), 0.0, 1.0)
    edge_taper = (pad_x * pad_y) ** 1.4

    alpha = np.clip(gauss * edge_taper * 0.78, 0.0, 1.0)

    out = np.zeros((height, width, 4), dtype=np.uint8)
    out[:, :, 0] = 10
    out[:, :, 1] = 16
    out[:, :, 2] = 26
    out[:, :, 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    return Image.fromarray(out, mode="RGBA")


SPECS = [
    (
        "icon_city_population",
        render_city_population_icon,
        (256, 256),
        "DemonShop_HudIcon_CityPopulation_v1",
        "Golden three-person silhouette icon for City Population HUD",
    ),
    (
        "backdrop_city_pop_glow",
        render_backdrop_glow,
        (512, 256),
        "DemonShop_HudBackdrop_CityPopGlow_v1",
        "Soft feathered dark elliptical backdrop for City Population HUD",
    ),
]


def build_preview(outputs: dict[str, Path]) -> None:
    """Create a bright-sky and dark-strip composite preview for visual inspection."""
    # Sky gradient mimicking bright blue daytime background from reference
    w, h = 760, 320
    yy = np.linspace(0.0, 1.0, h)[:, None]
    sky = np.zeros((h, w, 4), dtype=np.uint8)
    sky[:, :, 0] = (72 + 48 * yy).astype(np.uint8)
    sky[:, :, 1] = (158 + 38 * yy).astype(np.uint8)
    sky[:, :, 2] = (214 + 26 * yy).astype(np.uint8)
    sky[:, :, 3] = 255
    canvas = Image.fromarray(sky, mode="RGBA")

    backdrop = Image.open(outputs["backdrop_city_pop_glow"]).convert("RGBA").resize((660, 176), Image.Resampling.LANCZOS)
    canvas.paste(backdrop, (50, 22), backdrop)

    icon = Image.open(outputs["icon_city_population"]).convert("RGBA").resize((58, 58), Image.Resampling.LANCZOS)
    canvas.paste(icon, (380 - 29, 28), icon)

    # Decorative gold lines & diamonds preview
    draw = ImageDraw.Draw(canvas)
    draw.line([(160, 56), (312, 56)], fill=(238, 206, 128, 210), width=2)
    draw.line([(448, 56), (600, 56)], fill=(238, 206, 128, 210), width=2)

    # Bottom strip showing zoomed raw icons on dark checkboard
    strip = Image.new("RGBA", (760, 180), (16, 18, 26, 255))
    icon_big = Image.open(outputs["icon_city_population"]).convert("RGBA").resize((140, 140), Image.Resampling.LANCZOS)
    strip.paste(icon_big, (45, 20), icon_big)
    bg_small = Image.open(outputs["backdrop_city_pop_glow"]).convert("RGBA").resize((300, 150), Image.Resampling.LANCZOS)
    # Paste over light gray patch so feathering is clearly visible
    light_patch = Image.new("RGBA", (320, 160), (120, 165, 205, 255))
    light_patch.paste(bg_small, (10, 5), bg_small)
    strip.paste(light_patch, (390, 10))

    combined = Image.new("RGBA", (760, 500), (16, 18, 26, 255))
    combined.paste(canvas, (0, 0))
    combined.paste(strip, (0, 320))
    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    combined.save(PREVIEW_PATH, format="PNG")
    print(f"[PREVIEW] Saved -> {PREVIEW_PATH}")


def generate_icons() -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}
    for key, renderer, (w, h), _, _ in SPECS:
        img = renderer(w, h)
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
