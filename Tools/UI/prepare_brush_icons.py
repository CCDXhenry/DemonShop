"""Cut out PersonalShop brush icons from chroma-green renders, build preview, and optionally upload to Roblox Open Cloud."""
from __future__ import annotations

import argparse
from collections import deque
import hashlib
import json
import os
from pathlib import Path
import re
import time
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "BrushIcons"
ASSETS_JSON = ROOT / "Assets" / "UI" / "evil_shop_assets.json"
UPLOAD_MANIFEST = OUT_DIR / "brush_icons_upload_manifest.json"
ARTIFACT_DIR = Path(r"C:\Users\herong\.gemini\antigravity\brain\9a587f12-225e-4294-8746-e05971935ef4")
DEFAULT_PREVIEW_PATH = ARTIFACT_DIR / "scratch" / "brush_icons_preview.png"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

SPECS: list[dict[str, str]] = [
    {
        "key": "icon_brush_default",
        "asset_key": "icon_brush_default",
        "skin_id": "Default",
        "title": "STANDARD RUNE BRUSH",
        "subtitle": "DEFAULT APPEARANCE",
        "equipped": "EQUIPPED",
        "src": str(ARTIFACT_DIR / "raw_brush_default_1797996602921.jpg"),
        "display_name": "DemonShop_BrushIcon_Default_v1",
        "description": "PersonalShop icon for Default brush (PaintBrush)",
    },
    {
        "key": "icon_brush_bloodmoon",
        "asset_key": "icon_brush_bloodmoon",
        "skin_id": "BloodMoon",
        "title": "BLOOD MOON BRUSH",
        "subtitle": "60 Starting Cash + Brush",
        "equipped": "",
        "src": str(ARTIFACT_DIR / "raw_brush_bloodmoon_1797996556090.jpg"),
        "display_name": "DemonShop_BrushIcon_BloodMoon_v1",
        "description": "PersonalShop icon for Blood Moon brush (PaintBrush_BloodMoon)",
    },
    {
        "key": "icon_brush_masterabyss",
        "asset_key": "icon_brush_masterabyss",
        "skin_id": "MasterAbyss",
        "title": "MASTER ABYSS BRUSH",
        "subtitle": "+1 Rune & Faster Painting",
        "equipped": "",
        "src": str(ARTIFACT_DIR / "raw_brush_masterabyss_1797996445425.jpg"),
        "display_name": "DemonShop_BrushIcon_MasterAbyss_v1",
        "description": "PersonalShop icon for Master Abyss brush (PaintBrush_MasterAbyss)",
    },
]


def dilate_bool(mask: np.ndarray, radius: int) -> np.ndarray:
    """Dilate a 2D boolean mask by square radius."""
    out = mask.copy()
    for _ in range(radius):
        nxt = out.copy()
        nxt[1:, :] |= out[:-1, :]
        nxt[:-1, :] |= out[1:, :]
        nxt[:, 1:] |= out[:, :-1]
        nxt[:, :-1] |= out[:, 1:]
        nxt[1:, 1:] |= out[:-1, :-1]
        nxt[1:, :-1] |= out[:-1, 1:]
        nxt[:-1, 1:] |= out[1:, :-1]
        nxt[:-1, :-1] |= out[1:, 1:]
        out = nxt
    return out


def remove_green_backdrop(img: Image.Image) -> Image.Image:
    """Remove flat #00FF00 chroma-green backdrop while preserving cyan paint, gold bristles, and crisp ink outlines."""
    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.uint8)
    h, w, _ = arr.shape
    rgb = arr[:, :, :3].astype(np.float32)

    border_pixels = np.concatenate([
        rgb[0, :, :],
        rgb[-1, :, :],
        rgb[:, 0, :],
        rgb[:, -1, :],
    ], axis=0)
    bg_color = np.median(border_pixels, axis=0)

    diff = np.linalg.norm(rgb - bg_color, axis=2)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    # Pure green has g >> max(r, b). Cyan paint has b >= g, yellow has r >= g, so green_excess <= 0 on all foreground colors.
    green_excess = g - np.maximum(r, b)

    cand_ext = (diff <= 110.0) & (green_excess >= 65.0)
    cand_hole = (diff <= 85.0) & (green_excess >= 75.0)

    # 1. Exterior flood-fill from image borders
    is_bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if cand_ext[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if cand_ext[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not is_bg[ny, nx] and cand_ext[ny, nx]:
                is_bg[ny, nx] = True
                q.append((ny, nx))

    # 2. Enclosed green holes (if any)
    visited = is_bg.copy()
    ys, xs = np.where(cand_hole & (~visited))
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if visited[sy, sx]:
            continue
        comp: list[tuple[int, int]] = [(sy, sx)]
        visited[sy, sx] = True
        hq: deque[tuple[int, int]] = deque([(sy, sx)])
        while hq:
            cy, cx = hq.popleft()
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and cand_hole[ny, nx]:
                    visited[ny, nx] = True
                    comp.append((ny, nx))
                    hq.append((ny, nx))
        if len(comp) >= 20:
            for py, px in comp:
                is_bg[py, px] = True

    # 3. Anti-aliased edge feathering + green unmixing on 3px boundary ring
    alpha_f = np.where(is_bg, 0.0, 1.0).astype(np.float32)
    ring = dilate_bool(is_bg, 3) & (~is_bg)
    bg_ge = max(180.0, float(bg_color[1] - max(bg_color[0], bg_color[2])))
    soft = ring & (green_excess > 12.0)
    if np.any(soft):
        fg_frac = np.clip(1.0 - green_excess[soft] / bg_ge, 0.0, 1.0)
        new_alpha = np.clip((fg_frac - 0.16) / 0.66, 0.0, 1.0)
        alpha_f[soft] = new_alpha

        denom = np.maximum(fg_frac, 0.22)
        for ch_idx in range(3):
            unmixed = (rgb[:, :, ch_idx][soft] - (1.0 - fg_frac) * bg_color[ch_idx]) / denom
            rgb[:, :, ch_idx][soft] = np.clip(unmixed, 0.0, 255.0)

    # 4. Safe green despill strictly along boundary ring (never alters cyan/yellow/red/wood interiors)
    ring_rem = dilate_bool(is_bg, 4) & (alpha_f > 0.0)
    if np.any(ring_rem):
        r1 = rgb[:, :, 0][ring_rem]
        g1 = rgb[:, :, 1][ring_rem]
        b1 = rgb[:, :, 2][ring_rem]
        spill = np.maximum(0.0, g1 - np.maximum(r1, b1))
        has_spill = spill > 6.0
        if np.any(has_spill):
            g1[has_spill] = np.clip(g1[has_spill] - spill[has_spill] * 0.96, 0.0, 255.0)
            rgb[:, :, 1][ring_rem] = g1

    out_arr = np.zeros((h, w, 4), dtype=np.uint8)
    out_arr[:, :, :3] = np.round(rgb).astype(np.uint8)
    out_arr[:, :, 3] = np.round(alpha_f * 255.0).astype(np.uint8)
    return Image.fromarray(out_arr, mode="RGBA")


def trim_and_fit(rgba: Image.Image, target_size: int = 512, margin_ratio: float = 0.06) -> Image.Image:
    """Trim transparent margins and fit centered into a square transparent canvas."""
    arr = np.array(rgba)
    mask = arr[:, :, 3] > 12
    ys, xs = np.where(mask)
    if len(xs) == 0 or len(ys) == 0:
        raise RuntimeError("No foreground pixels detected after background removal")
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    cropped = rgba.crop((x0, y0, x1, y1))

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


def draw_checker_rect(img: Image.Image, x0: int, y0: int, w: int, h: int, tile: int = 16) -> None:
    """Draw a clean light/gray checkerboard backdrop to verify transparency cutout quality."""
    draw = ImageDraw.Draw(img)
    for ty in range(0, h, tile):
        for tx in range(0, w, tile):
            color = (232, 234, 240, 255) if ((tx // tile + ty // tile) % 2 == 0) else (196, 200, 210, 255)
            draw.rectangle((x0 + tx, y0 + ty, min(x0 + tx + tile, x0 + w), min(y0 + ty + tile, y0 + h)), fill=color)


def build_preview(outputs: dict[str, Path], preview_path: Path) -> None:
    """Render 3-column preview: top row matches PersonalShop cards; bottom row shows checkerboard transparency."""
    card_w, card_h = 378, 420
    checker_h = 300
    pad = 24
    canvas_w = pad * 4 + card_w * 3
    canvas_h = pad * 3 + card_h + checker_h
    canvas = Image.new("RGBA", (canvas_w, canvas_h), (24, 16, 38, 255))
    draw = ImageDraw.Draw(canvas)

    try:
        font_title = ImageFont.truetype("arialbd.ttf", 22)
        font_sub = ImageFont.truetype("arialbd.ttf", 19)
        font_badge = ImageFont.truetype("arialbd.ttf", 15)
    except OSError:
        font_title = ImageFont.load_default()
        font_sub = ImageFont.load_default()
        font_badge = ImageFont.load_default()

    for idx, spec in enumerate(SPECS):
        x0 = pad + idx * (card_w + pad)
        y0 = pad
        x1 = x0 + card_w
        y1 = y0 + card_h

        # Top row: dark purple PersonalShop card mockup
        draw.rounded_rectangle((x0, y0, x1, y1), radius=20, fill=(46, 31, 71, 255), outline=(138, 98, 210, 255), width=4)
        draw.text((x0 + card_w // 2, y0 + 34), spec["title"], fill=(255, 255, 255, 255), font=font_title, anchor="mm")
        if spec["equipped"]:
            draw.rounded_rectangle((x1 - 122, y0 + 62, x1 - 16, y0 + 96), radius=8, fill=(255, 214, 70, 255))
            draw.text((x1 - 69, y0 + 79), spec["equipped"], fill=(0, 0, 0, 255), font=font_badge, anchor="mm")

        icon_card = Image.open(outputs[spec["key"]]).convert("RGBA").resize((220, 220), Image.Resampling.LANCZOS)
        canvas.paste(icon_card, (x0 + (card_w - 220) // 2, y0 + 74), icon_card)

        # CompareFrame mockup showing single-line description aligned with 3D standSubtitle_t
        draw.rounded_rectangle((x0 + 24, y0 + 312, x1 - 24, y0 + 388), radius=12, fill=(32, 20, 52, 255), outline=(104, 76, 160, 255), width=3)
        draw.text((x0 + card_w // 2, y0 + 350), spec["subtitle"], fill=(255, 220, 96, 255), font=font_sub, anchor="mm")

        # Bottom row: checkerboard transparency check
        cy0 = y1 + pad
        draw_checker_rect(canvas, x0, cy0, card_w, checker_h, tile=16)
        draw.rectangle((x0, cy0, x1, cy0 + checker_h), outline=(120, 128, 148, 255), width=2)
        icon_chk = Image.open(outputs[spec["key"]]).convert("RGBA").resize((260, 260), Image.Resampling.LANCZOS)
        canvas.paste(icon_chk, (x0 + (card_w - 260) // 2, cy0 + (checker_h - 260) // 2), icon_chk)

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(preview_path, format="PNG")
    print(f"[PREVIEW] Saved -> {preview_path}")


def cut_icons(preview_path: Path) -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}
    for spec in SPECS:
        src_path = Path(spec["src"])
        if not src_path.is_file():
            raise SystemExit(f"Missing raw image: {src_path}")
        raw = Image.open(src_path)
        clean = remove_green_backdrop(raw)
        final_img = trim_and_fit(clean, target_size=512, margin_ratio=0.06)
        out_path = OUT_DIR / f"{spec['key']}.png"
        final_img.save(out_path, format="PNG")
        outputs[spec["key"]] = out_path
        arr = np.array(final_img)
        opaque_pct = float((arr[:, :, 3] > 200).mean() * 100.0)
        print(f"[CUT] {spec['key']} -> {out_path} ({final_img.size}, opaque={opaque_pct:.1f}%)")

    build_preview(outputs, preview_path)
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

    for spec in SPECS:
        key = spec["key"]
        asset_key = spec["asset_key"]
        png_path = outputs[key]
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            uri = f"rbxassetid://{entry['imageAssetId']}"
            assets_json[asset_key] = uri
            print(f"[SKIP] {key} unchanged -> {uri}")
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
                "operation": resp.json()["path"],
            }
            manifest[key] = entry
            UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        result = entry["result"] if (isinstance(entry, dict) and entry.get("sha256") == digest and isinstance(entry.get("result"), dict)) else poll_operation(headers, entry["operation"])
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
            assets_json[asset_key] = uri
            print(f"[OK] {key}: Decal={decal_id}, Image={uri}")
        else:
            raise SystemExit(f"[ERR] {key}: Decal={decal_id}, could not resolve Image via asset-delivery-api or childOperations")

    ASSETS_JSON.write_text(json.dumps(assets_json, indent=2) + "\n", encoding="utf-8")
    print(f"[DONE] Updated {ASSETS_JSON}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upload", action="store_true", help="Upload cut PNGs to Roblox Open Cloud and update evil_shop_assets.json")
    parser.add_argument("--preview-path", type=Path, default=DEFAULT_PREVIEW_PATH)
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    outputs = cut_icons(args.preview_path)
    if args.upload:
        upload_icons(outputs, args.api_key_env)


if __name__ == "__main__":
    main()
