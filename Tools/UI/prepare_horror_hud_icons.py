"""Cut out 6 Style-B horror HUD icons with transparent backgrounds and upload to Roblox Open Cloud."""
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
UPLOAD_MANIFEST = OUT_DIR / "horror_hud_icons_upload_manifest.json"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

STYLE_B_SHEET = Path(
    r"C:\Users\herong\.gemini\antigravity\brain\91b9a00d-c047-4dc3-abe7-841b1d7c7e1e\basement_event_icons_style_b_flat_1796953282328.jpg"
)
MONSTER_SHEET = Path(
    r"C:\Users\herong\.gemini\antigravity\brain\91b9a00d-c047-4dc3-abe7-841b1d7c7e1e\monster_icons_style_b_models_1796953989883.jpg"
)

SPECS: list[tuple[str, Path, int, int, str, str]] = [
    # (asset_key, sheet_path, expected_count, slot_index, display_name, description)
    ("icon_event_wall_ritual", STYLE_B_SHEET, 5, 0, "DemonShop_HudIcon_WallRitual_v1", "HUD icon for basement wall ritual event"),
    ("icon_event_mutating_corpse", STYLE_B_SHEET, 5, 2, "DemonShop_HudIcon_MutatingCorpse_v1", "HUD icon for basement mutating corpse event"),
    ("icon_event_monster_egg", STYLE_B_SHEET, 5, 3, "DemonShop_HudIcon_MonsterEgg_v1", "HUD icon for basement monster egg event"),
    ("icon_event_monster_a", MONSTER_SHEET, 3, 0, "DemonShop_HudIcon_MonsterA_v1", "HUD icon for 1F Fog Stalker (Monster A)"),
    ("icon_event_monster_b", MONSTER_SHEET, 3, 1, "DemonShop_HudIcon_MonsterB_v1", "HUD icon for basement Ritual Fiend (Monster B)"),
    ("icon_event_monster_c", MONSTER_SHEET, 3, 2, "DemonShop_HudIcon_MonsterC_v1", "HUD icon for Abyssal Hatchling (Monster C)"),
]


def detect_column_spans(arr: np.ndarray, expected_count: int) -> list[tuple[int, int]]:
    """Find horizontal [x0, x1) spans for each icon in a 1xN sprite sheet."""
    h, w, _ = arr.shape
    rgb = arr[:, :, :3].astype(np.float32)
    border = np.concatenate([rgb[0, :, :], rgb[-1, :, :], rgb[:, 0, :], rgb[:, -1, :]], axis=0)
    bg = np.median(border, axis=0)
    dist = np.linalg.norm(rgb - bg, axis=2)
    col_active = np.max(dist, axis=0) > 22.0

    spans: list[tuple[int, int]] = []
    in_span = False
    start = 0
    for x in range(w):
        if col_active[x] and not in_span:
            in_span = True
            start = x
        elif not col_active[x] and in_span:
            in_span = False
            if x - start >= 16:
                spans.append((start, x))
    if in_span and w - start >= 16:
        spans.append((start, w))

    # Merge spans separated by small gaps (< 2% width)
    merged: list[tuple[int, int]] = []
    min_gap = max(8, int(w * 0.015))
    for s0, s1 in spans:
        if merged and s0 - merged[-1][1] < min_gap:
            merged[-1] = (merged[-1][0], s1)
        else:
            merged.append((s0, s1))

    if len(merged) != expected_count:
        step = w / expected_count
        return [(int(round(i * step)), int(round((i + 1) * step))) for i in range(expected_count)]

    # Expand each span slightly to keep outer neon glow
    pad = max(16, int(w * 0.02))
    padded: list[tuple[int, int]] = []
    for idx, (s0, s1) in enumerate(merged):
        left_limit = 0 if idx == 0 else (merged[idx - 1][1] + s0) // 2
        right_limit = w if idx == len(merged) - 1 else (s1 + merged[idx + 1][0]) // 2
        padded.append((max(left_limit, s0 - pad), min(right_limit, s1 + pad)))
    return padded


PREVIEW_PATH = Path(
    r"C:\Users\herong\.gemini\antigravity\brain\91b9a00d-c047-4dc3-abe7-841b1d7c7e1e\enhanced_icons_preview.png"
)

def dilate_2d(arr: np.ndarray, radius: int) -> np.ndarray:
    """Separable 2D max-filter over HxW or HxWxC arrays using pure NumPy."""
    if radius <= 0:
        return arr
    padded_h = np.pad(arr, ((radius, radius), (0, 0)) + (((0, 0),) if arr.ndim == 3 else ()), mode="edge")
    out_h = arr.copy()
    h = arr.shape[0]
    for dy in range(-radius, radius + 1):
        sl = padded_h[radius + dy : radius + dy + h]
        out_h = np.maximum(out_h, sl)
    padded_w = np.pad(out_h, ((0, 0), (radius, radius)) + (((0, 0),) if arr.ndim == 3 else ()), mode="edge")
    out = out_h.copy()
    w = arr.shape[1]
    for dx in range(-radius, radius + 1):
        sl = padded_w[:, radius + dx : radius + dx + w]
        out = np.maximum(out, sl)
    return out


def cutout_neon_icon(cell_rgb: np.ndarray, target_size: int = 256, margin_ratio: float = 0.04) -> Image.Image:
    """Remove dark charcoal background, thicken neon strokes, and brighten cores for small HUD clarity."""
    h, w, _ = cell_rgb.shape
    rgb = cell_rgb[:, :, :3].astype(np.float32)
    border = np.concatenate([rgb[0, :, :], rgb[-1, :, :], rgb[:, 0, :], rgb[:, -1, :]], axis=0)
    bg = np.median(border, axis=0)

    dist = np.linalg.norm(rgb - bg, axis=2)
    glow = np.maximum(rgb - bg[None, None, :], 0.0)
    peak = np.max(glow, axis=2)

    # Additive-glow unmixing against dark charcoal bg: keeps outer glow pure neon without dark/muddy fringe
    alpha_f = np.clip((peak - 8.0) / 135.0, 0.0, 1.0)
    alpha_f = np.where(dist <= 11.0, 0.0, alpha_f)
    alpha_f = np.where(alpha_f > 0.0, np.power(alpha_f, 0.85), 0.0)

    norm_scale = np.maximum(peak[:, :, None] / 255.0, 0.04)
    fg = np.clip(glow / norm_scale, 0.0, 255.0)
    core_blend = np.clip((peak[:, :, None] - 130.0) / 90.0, 0.0, 1.0)
    fg = fg * (1.0 - core_blend) + rgb * core_blend

    # Thicken lines with 2px dilation so 40x40px HUD rendering remains crisp and bold
    premul = fg * alpha_f[:, :, None]
    dil_alpha = dilate_2d(alpha_f, 2)
    dil_premul = dilate_2d(premul, 2)
    dil_peak = dilate_2d(peak, 2)

    fg_bold = np.where(dil_alpha[:, :, None] > 0.04, dil_premul / np.maximum(dil_alpha[:, :, None], 0.04), 0.0)
    fg_bold = np.clip(fg_bold * 1.25, 0.0, 255.0)
    white_core = 0.28 * np.clip((dil_peak[:, :, None] - 115.0) / 135.0, 0.0, 1.0)
    fg_bold = np.clip(fg_bold * (1.0 - white_core) + 255.0 * white_core, 0.0, 255.0)

    alpha_steep = np.where(dil_alpha > 0.04, np.clip(dil_alpha * 1.55, 0.0, 1.0), 0.0)

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[:, :, :3] = fg_bold.astype(np.uint8)
    rgba[:, :, 3] = np.round(alpha_steep * 255.0).astype(np.uint8)

    mask = rgba[:, :, 3] > 10
    ys, xs = np.where(mask)
    if len(xs) == 0 or len(ys) == 0:
        raise RuntimeError("No foreground pixels detected after background removal")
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
    ox = (target_size - nw) // 2
    oy = (target_size - nh) // 2
    canvas.paste(resized, (ox, oy), resized)
    return canvas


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


def resolve_image_id_from_decal(headers: dict[str, str], decal_id: str) -> str:
    for _ in range(8):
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


def cut_icons() -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sheet_cache: dict[Path, tuple[np.ndarray, list[tuple[int, int]]]] = {}
    outputs: dict[str, Path] = {}

    for key, sheet_path, expected_count, slot_idx, _, _ in SPECS:
        if sheet_path not in sheet_cache:
            if not sheet_path.is_file():
                raise SystemExit(f"Missing source sheet: {sheet_path}")
            arr = np.array(Image.open(sheet_path).convert("RGB"))
            spans = detect_column_spans(arr, expected_count)
            sheet_cache[sheet_path] = (arr, spans)
        arr, spans = sheet_cache[sheet_path]
        x0, x1 = spans[slot_idx]
        cell = arr[:, x0:x1, :]
        icon = cutout_neon_icon(cell, target_size=256, margin_ratio=0.04)
        out_path = OUT_DIR / f"{key}.png"
        icon.save(out_path, format="PNG")
        outputs[key] = out_path
        print(f"[CUT] {key} -> {out_path} (span={x0}:{x1}, size={icon.size})")

    build_badge_preview(outputs)
    return outputs


def build_badge_preview(outputs: dict[str, Path]) -> None:
    """Render a 1x6 simulation of all icons inside #08050D circular badges (large + 48px HUD scale)."""
    order = [
        ("icon_event_monster_a", (255, 115, 72)),
        ("icon_event_wall_ritual", (245, 85, 115)),
        ("icon_event_monster_b", (255, 70, 95)),
        ("icon_event_mutating_corpse", (210, 115, 255)),
        ("icon_event_monster_egg", (255, 95, 195)),
        ("icon_event_monster_c", (255, 70, 115)),
    ]
    canvas = Image.new("RGBA", (960, 290), (20, 14, 30, 255))
    draw = ImageDraw.Draw(canvas)

    # Row 1: 128x128 enlarged circular badges (104x104 icon)
    for idx, (key, stroke_rgb) in enumerate(order):
        cx = 90 + idx * 156
        cy = 88
        r = 62
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(8, 5, 13, 255), outline=stroke_rgb + (240,), width=5)
        icon_img = Image.open(outputs[key]).convert("RGBA").resize((104, 104), Image.Resampling.LANCZOS)
        canvas.paste(icon_img, (cx - 52, cy - 52), icon_img)

    # Row 2: Simulated 330x42 HUD card bars with real 48x48 circular badges (40x40 icon)
    for idx, (key, stroke_rgb) in enumerate(order):
        col = idx % 3
        row = idx // 3
        bx = 42 + col * 310
        by = 178 + row * 54
        draw.rounded_rectangle((bx, by, bx + 290, by + 42), radius=8, fill=(20, 14, 30, 230), outline=stroke_rgb + (200,), width=2)
        draw.rounded_rectangle((bx + 44, by + 7, bx + 282, by + 35), radius=6, fill=(14, 10, 22, 230))
        draw.rounded_rectangle((bx + 44, by + 7, bx + 190, by + 35), radius=6, fill=stroke_rgb + (220,))
        cx = bx + 16
        cy = by + 21
        r = 24
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(8, 5, 13, 255), outline=stroke_rgb + (245,), width=3)
        icon_img = Image.open(outputs[key]).convert("RGBA").resize((40, 40), Image.Resampling.LANCZOS)
        canvas.paste(icon_img, (cx - 20, cy - 20), icon_img)

    canvas.save(PREVIEW_PATH, format="PNG")
    print(f"[PREVIEW] Saved badge simulation -> {PREVIEW_PATH}")


def upload_icons(outputs: dict[str, Path], api_key_env: str) -> None:
    api_key = resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest = json.loads(UPLOAD_MANIFEST.read_text("utf-8")) if UPLOAD_MANIFEST.is_file() else {}
    assets_json = json.loads(ASSETS_JSON.read_text("utf-8")) if ASSETS_JSON.is_file() else {}

    for key, _, _, _, display_name, desc in SPECS:
        png_path = outputs[key]
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if (
            isinstance(entry, dict)
            and entry.get("sha256") == digest
            and entry.get("imageAssetId")
        ):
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
    parser.add_argument("--cut-only", action="store_true", help="Only cut transparent PNGs without uploading")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    outputs = cut_icons()
    if not args.cut_only:
        upload_icons(outputs, args.api_key_env)


if __name__ == "__main__":
    main()
