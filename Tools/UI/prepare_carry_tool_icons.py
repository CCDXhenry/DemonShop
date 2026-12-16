"""Cut out Lv.2~Lv.5 carry tool icons with transparent backgrounds, build preview, and optionally upload to Roblox Open Cloud."""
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
OUT_DIR = ROOT / "Assets" / "UI" / "CarryIcons"
ASSETS_JSON = ROOT / "Assets" / "UI" / "evil_shop_assets.json"
UPLOAD_MANIFEST = OUT_DIR / "carry_icons_upload_manifest.json"
ARTIFACT_DIR = Path(r"C:\Users\herong\.gemini\antigravity\brain\8ec93700-eecd-4c57-a810-cab44bbe1407")
DEFAULT_PREVIEW_PATH = ARTIFACT_DIR / "carry_icons_preview.png"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

SPECS: list[dict[str, str]] = [
    {
        "key": "icon_carry_t1_frame",
        "asset_key": "icon_carry_t1_frame",
        "level": "Lv.2",
        "title": "CARRY FRAME",
        "src": str(ARTIFACT_DIR / "raw_carry_t1_frame_v2_1797402439485.jpg"),
        "display_name": "DemonShop_CarryIcon_T1_Frame_v1",
        "description": "Shop icon for Lv.2 Carry Frame (CarryRig_T1)",
    },
    {
        "key": "icon_carry_t2_basket",
        "asset_key": "icon_carry_t2_basket",
        "level": "Lv.3",
        "title": "WIRE BASKET",
        "src": str(ARTIFACT_DIR / "raw_carry_t2_basket_1797402427522.jpg"),
        "display_name": "DemonShop_CarryIcon_T2_Basket_v1",
        "description": "Shop icon for Lv.3 Wire Basket (CarryRig_T2)",
    },
    {
        "key": "icon_carry_t3_wagon",
        "asset_key": "icon_carry_t3_wagon",
        "level": "Lv.4",
        "title": "CAMPING WAGON",
        "src": str(ARTIFACT_DIR / "raw_carry_t3_wagon_v2_1797402447068.jpg"),
        "display_name": "DemonShop_CarryIcon_T3_Wagon_v1",
        "description": "Shop icon for Lv.4 Camping Wagon (CarryRig_T3)",
    },
    {
        "key": "icon_carry_t4_cart",
        "asset_key": "icon_carry_t4_cart",
        "level": "Lv.5",
        "title": "SHOPPING CART",
        "src": str(ARTIFACT_DIR / "raw_carry_t4_cart_1797402419061.jpg"),
        "display_name": "DemonShop_CarryIcon_T4_Cart_v1",
        "description": "Shop icon for Lv.5 Shopping Cart (CarryRig_T4)",
    },
]


def dilate_bool(mask: np.ndarray, radius: int) -> np.ndarray:
    """Dilate a 2D boolean mask by square radius."""
    out = mask.copy()
    h, w = mask.shape
    for _ in range(radius):
        nxt = out.copy()
        nxt[1:, :] |= out[:-1, :]
        nxt[:-1, :] |= out[1:, :]
        nxt[:, 1:] |= out[:, :-1]
        nxt[:, :-1] |= out[:, 1:]
        # Keep diagonals for smooth edge ring
        nxt[1:, 1:] |= out[:-1, :-1]
        nxt[1:, :-1] |= out[:-1, 1:]
        nxt[:-1, 1:] |= out[1:, :-1]
        nxt[:-1, :-1] |= out[1:, 1:]
        out = nxt
    assert out.shape == (h, w)
    return out


def remove_magenta_backdrop(img: Image.Image) -> Image.Image:
    """Remove exterior and enclosed #FF00FF magenta backdrop with anti-aliased de-fringing."""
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
    # Magenta has both R >> G and B >> G, whereas red plastic has B ~= G and cool steel has R <= G
    mag_excess = np.minimum(r - g, b - g)

    cand_ext = (diff <= 75.0) & (mag_excess >= 60.0)
    # Tight wire-mesh slivers can be darkened by JPEG/anti-aliasing; foreground has no magenta at all
    cand_hole = mag_excess >= 42.0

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

    # 2. Enclosed holes (wire mesh gaps, frame openings, wheel cutouts)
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
        if len(comp) >= 1:
            for py, px in comp:
                is_bg[py, px] = True

    # 3. Anti-aliased edge feathering + magenta unmixing & despill
    alpha_f = np.where(is_bg, 0.0, 1.0).astype(np.float32)
    ring = dilate_bool(is_bg, 3) & (~is_bg)
    soft = ring & (mag_excess > 10.0)
    if np.any(soft):
        bg_mag = max(180.0, float(min(bg_color[0] - bg_color[1], bg_color[2] - bg_color[1])))
        fg_frac = np.clip(1.0 - mag_excess[soft] / bg_mag, 0.0, 1.0)
        # Remap soft alpha to trim faint JPEG compression halo while keeping smooth ink edges
        new_alpha = np.clip((fg_frac - 0.18) / 0.62, 0.0, 1.0)
        alpha_f[soft] = new_alpha

        # Unmix foreground RGB from magenta screen
        denom = np.maximum(fg_frac, 0.22)
        for ch_idx in range(3):
            unmixed = (rgb[:, :, ch_idx][soft] - (1.0 - fg_frac) * bg_color[ch_idx]) / denom
            rgb[:, :, ch_idx][soft] = np.clip(unmixed, 0.0, 255.0)

    # 4. Global magenta despill on remaining pixels to guarantee zero purple/pink fringe anywhere
    rem = alpha_f > 0.0
    if np.any(rem):
        r1 = rgb[:, :, 0][rem]
        g1 = rgb[:, :, 1][rem]
        b1 = rgb[:, :, 2][rem]
        spill = np.maximum(0.0, np.minimum(r1 - g1, b1 - g1))
        has_spill = spill > 8.0
        if np.any(has_spill):
            r1[has_spill] = np.clip(r1[has_spill] - spill[has_spill] * 0.92, 0.0, 255.0)
            b1[has_spill] = np.clip(b1[has_spill] - spill[has_spill] * 0.92, 0.0, 255.0)
            rgb[:, :, 0][rem] = r1
            rgb[:, :, 2][rem] = b1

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


def build_preview(outputs: dict[str, Path], preview_path: Path) -> None:
    """Render a 2x2 shop-card preview on #2E1F47 dark purple cards."""
    card_w, card_h = 460, 460
    pad = 28
    canvas_w = pad * 3 + card_w * 2
    canvas_h = pad * 3 + card_h * 2
    canvas = Image.new("RGBA", (canvas_w, canvas_h), (24, 16, 38, 255))
    draw = ImageDraw.Draw(canvas)

    try:
        font_title = ImageFont.truetype("arialbd.ttf", 24)
        font_sub = ImageFont.truetype("arialbd.ttf", 18)
    except OSError:
        font_title = ImageFont.load_default()
        font_sub = ImageFont.load_default()

    for idx, spec in enumerate(SPECS):
        col = idx % 2
        row = idx // 2
        x0 = pad + col * (card_w + pad)
        y0 = pad + row * (card_h + pad)
        x1 = x0 + card_w
        y1 = y0 + card_h

        # Dark purple shop card + inner highlight frame
        draw.rounded_rectangle(
            (x0, y0, x1, y1),
            radius=22,
            fill=(46, 31, 71, 255),
            outline=(138, 98, 210, 255),
            width=4,
        )
        draw.rounded_rectangle(
            (x0 + 18, y0 + 68, x1 - 18, y1 - 24),
            radius=16,
            fill=(34, 22, 54, 255),
            outline=(82, 58, 128, 255),
            width=2,
        )

        # Header text
        draw.text((x0 + 22, y0 + 22), f"{spec['level']}  {spec['title']}", fill=(255, 255, 255, 255), font=font_title)
        draw.text((x1 - 114, y0 + 25), "EQUIPPED", fill=(255, 214, 70, 255), font=font_sub)

        # Paste transparent icon fitted cleanly inside card
        icon = Image.open(outputs[spec["key"]]).convert("RGBA").resize((320, 320), Image.Resampling.LANCZOS)
        ix = x0 + (card_w - 320) // 2
        iy = y0 + 82
        canvas.paste(icon, (ix, iy), icon)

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
        clean = remove_magenta_backdrop(raw)
        final_img = trim_and_fit(clean, target_size=512, margin_ratio=0.06)
        out_path = OUT_DIR / f"{spec['key']}.png"
        final_img.save(out_path, format="PNG")
        outputs[spec["key"]] = out_path
        print(f"[CUT] {spec['key']} -> {out_path} ({final_img.size})")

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
