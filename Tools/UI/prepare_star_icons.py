"""Cut out, center, and upload the selected DemonShop star UI icons (scheme A) to Roblox Open Cloud."""
from __future__ import annotations

import argparse
from collections import deque
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import time

import numpy as np
from PIL import Image
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "StarIcons"
MANIFEST_PATH = OUT_DIR / "star_icons_manifest.json"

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
    for _ in range(12):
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


def remove_magenta_backdrop(img: Image.Image) -> np.ndarray:
    """Flood-fill remove solid magenta (#FF00FF) background and despill edge pixels."""
    rgba = np.array(img.convert("RGBA"), dtype=np.uint8)
    h, w, _ = rgba.shape
    rgb = rgba[:, :, :3].astype(np.float32)

    border = np.concatenate(
        [rgb[0, :, :], rgb[-1, :, :], rgb[:, 0, :], rgb[:, -1, :]],
        axis=0,
    )
    bg = np.median(border, axis=0)
    diff = np.linalg.norm(rgb - bg, axis=2)

    # Strong magenta signature: R and B much higher than G
    magenta_score = np.minimum(rgb[:, :, 0], rgb[:, :, 2]) - rgb[:, :, 1]
    is_bg_cand = (diff < 85.0) & (magenta_score > 70.0)

    is_bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_bg_cand[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_bg_cand[y, x] and not is_bg[y, x]:
                is_bg[y, x] = True
                q.append((y, x))
    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not is_bg[ny, nx] and is_bg_cand[ny, nx]:
                is_bg[ny, nx] = True
                q.append((ny, nx))

    alpha = np.where(is_bg, 0.0, 255.0).astype(np.float32)

    # Soften the 1-2px magenta-contaminated anti-aliased fringe and despill
    fg_mask = ~is_bg
    near_bg = np.zeros((h, w), dtype=bool)
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
        shifted = np.roll(np.roll(is_bg, dy, axis=0), dx, axis=1)
        near_bg |= shifted
    fringe = fg_mask & near_bg

    # On fringe pixels, estimate alpha from distance to magenta & remove magenta spill
    fringe_mag = (magenta_score > 25.0) & fringe
    # How much of the pixel is magenta vs foreground
    blend = np.clip((diff - 22.0) / 110.0, 0.0, 1.0)
    alpha[fringe_mag] = np.minimum(alpha[fringe_mag], blend[fringe_mag] * 255.0)
    # Remove any pixel that is still mostly magenta in the outer fringe
    alpha[fringe & (magenta_score > 60.0) & (diff < 120.0)] = 0.0

    # Despill outer 3px ring where magenta leaks into bright or dark outlines
    ring = np.zeros((h, w), dtype=bool)
    cur = is_bg.copy()
    for _ in range(3):
        nxt = cur.copy()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            nxt |= np.roll(np.roll(cur, dy, axis=0), dx, axis=1)
        ring |= nxt & fg_mask
        cur = nxt

    despill_mask = ring & (magenta_score > 10.0)
    r = rgb[:, :, 0]
    g = rgb[:, :, 1]
    b = rgb[:, :, 2]
    # For dark outlines or warm yellow stars, B should not exceed max(G, some fraction of R)
    # Clamp B down to G on magenta-leaning fringe pixels, and clamp R slightly if pixel is very dark purple-pink
    excess = np.maximum(0.0, np.minimum(r, b) - g)
    r_clean = r.copy()
    b_clean = b.copy()
    # Subtract excess magenta equally from R and B so neutral dark outline stays dark neutral, yellow star stays yellow
    b_clean[despill_mask] = np.clip(b[despill_mask] - excess[despill_mask], 0.0, 255.0)
    r_clean[despill_mask] = np.clip(r[despill_mask] - excess[despill_mask] * 0.65, 0.0, 255.0)

    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, 0] = np.round(np.clip(r_clean, 0.0, 255.0)).astype(np.uint8)
    out[:, :, 1] = np.round(np.clip(g, 0.0, 255.0)).astype(np.uint8)
    out[:, :, 2] = np.round(np.clip(b_clean, 0.0, 255.0)).astype(np.uint8)
    out[:, :, 3] = np.round(np.clip(alpha, 0.0, 255.0)).astype(np.uint8)
    return out


def split_three_icons(rgba: np.ndarray) -> list[np.ndarray]:
    """Split horizontally arranged 3 icons using column foreground occupancy."""
    h, w, _ = rgba.shape
    col_has_fg = (rgba[:, :, 3] > 20).sum(axis=0) > 4
    segments: list[tuple[int, int]] = []
    in_seg = False
    start = 0
    for x in range(w):
        if col_has_fg[x] and not in_seg:
            start = x
            in_seg = True
        elif not col_has_fg[x] and in_seg:
            if x - start > 30:
                segments.append((start, x))
            in_seg = False
    if in_seg and w - start > 30:
        segments.append((start, w))

    if len(segments) != 3:
        raise RuntimeError(f"Expected 3 horizontal icon segments, got {len(segments)}: {segments}")

    crops: list[np.ndarray] = []
    for x0, x1 in segments:
        pad = 6
        cx0 = max(0, x0 - pad)
        cx1 = min(w, x1 + pad)
        sub = rgba[:, cx0:cx1, :]
        ys, xs = np.where(sub[:, :, 3] > 20)
        y0, y1 = max(0, int(ys.min()) - pad), min(h, int(ys.max()) + 1 + pad)
        sx0, sx1 = max(0, int(xs.min()) - pad), min(sub.shape[1], int(xs.max()) + 1 + pad)
        crops.append(sub[y0:y1, sx0:sx1, :])
    return crops


def center_on_canvas(crop: np.ndarray, target_size: int = 256, margin_ratio: float = 0.06) -> Image.Image:
    pil = Image.fromarray(crop, mode="RGBA")
    cw, ch = pil.size
    max_dim = int(round(target_size * (1.0 - 2.0 * margin_ratio)))
    scale = min(max_dim / cw, max_dim / ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = pil.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
    canvas.paste(resized, ((target_size - nw) // 2, (target_size - nh) // 2), resized)
    return canvas


def upload_assets(specs: list[tuple[str, Path, str, str]], api_key_env: str) -> None:
    api_key = resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest = json.loads(MANIFEST_PATH.read_text("utf-8")) if MANIFEST_PATH.is_file() else {}

    for key, png_path, display_name, desc in specs:
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            print(f"[SKIP] {key} unchanged -> rbxassetid://{entry['imageAssetId']}")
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
            MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        result = poll_operation(headers, entry["operation"])
        decal_id = str(result.get("response", {}).get("assetId") or result.get("path", "").split("/")[-1])
        assert decal_id.isdigit(), f"Missing decalId in {result}"
        image_id = resolve_image_id_from_decal(headers, decal_id)
        entry["decalAssetId"] = decal_id
        entry["imageAssetId"] = image_id
        entry["result"] = result
        manifest[key] = entry
        MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        if image_id:
            print(f"[OK] {key}: Decal={decal_id}, Image=rbxassetid://{image_id}")
        else:
            print(f"[WARN] {key}: Decal={decal_id}, could not resolve Image via asset-delivery-api")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", required=True, type=Path)
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    raw_dst = OUT_DIR / "star_sheet_raw.jpg"
    if args.src.resolve() != raw_dst.resolve():
        shutil.copy2(args.src, raw_dst)

    rgba = remove_magenta_backdrop(Image.open(raw_dst))
    crops = split_three_icons(rgba)
    names = ["star_lit.png", "star_empty.png", "star_spark.png"]
    out_paths: list[Path] = []
    for name, crop in zip(names, crops):
        canvas = center_on_canvas(crop, target_size=256, margin_ratio=0.06)
        dst = OUT_DIR / name
        canvas.save(dst, format="PNG")
        out_paths.append(dst)
        print(f"[PREP] {dst} (crop={crop.shape[1]}x{crop.shape[0]})")

    if not args.prepare_only:
        specs = [
            (
                "star_lit",
                out_paths[0],
                "DemonShop_Shop_StarLit_v1",
                "Shop weapon/carry star progress lit gold cartoon star icon",
            ),
            (
                "star_empty",
                out_paths[1],
                "DemonShop_Shop_StarEmpty_v1",
                "Shop weapon/carry star progress unlit dark socket star icon",
            ),
            (
                "star_spark",
                out_paths[2],
                "DemonShop_Shop_StarSpark_v1",
                "Shop star upgrade burst 4-point sparkle particle icon",
            ),
        ]
        upload_assets(specs, args.api_key_env)


if __name__ == "__main__":
    main()
