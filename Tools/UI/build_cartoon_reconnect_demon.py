"""Build a 100% on-model chibi cartoon panicked demon skull icon from the game's clean wipe skull base, and upload to Open Cloud."""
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
BASE_PNG = ROOT / "Assets" / "UI" / "Horror" / "icon_wipe_cartoon_skull.png"
REF_PNG = ROOT / "Assets" / "UI" / "Horror" / "icon_settlement_fail_skull.png"
OUT_DIR = ROOT / "Assets" / "UI" / "ReconnectIcons"
OUT_PNG = OUT_DIR / "icon_reconnect_emblem.png"
COMPARE_PNG = OUT_DIR / "_cartoon_demon_compare.png"
MANIFEST_PATH = OUT_DIR / "reconnect_icons_manifest.json"
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

# Colors sampled directly from Assets/UI/Horror/icon_wipe_cartoon_skull.png
CREAM_FILL = (250, 235, 207, 255)
OUTLINE_MAROON = (93, 1, 17, 255)
SWEAT_DARK = (58, 178, 255, 255)
SWEAT_LIGHT = (172, 234, 255, 255)


def erase_x_eyes(base: Image.Image) -> Image.Image:
    """Erase the two X-eye connected regions cleanly using the sampled cream face fill."""
    arr = np.array(base.convert("RGBA"))
    h, w = arr.shape[:2]
    # Replace interior of the two eye regions (leaving nose comp at x=549..693, y=859..976 untouched)
    left_box = (210, 565, 568, 908)
    right_box = (680, 565, 1038, 908)

    for x0, y0, x1, y1 in (left_box, right_box):
        sub = arr[y0:y1, x0:x1]
        # Keep bottom-inner corner near nose clear
        ys, xs = np.mgrid[y0:y1, x0:x1]
        # Only erase dark/maroon-ish pixels inside the eye bounding area
        is_eye_ink = (sub[:, :, 3] > 80) & (sub[:, :, 0] < 190) & (sub[:, :, 1] < 140)
        # Protect outer cheek contour pixels far to bottom-left / bottom-right
        cx = (x0 + x1) * 0.5
        cy = (y0 + y1) * 0.5
        dist_ok = ((xs - cx) / 190.0) ** 2 + ((ys - cy) / 185.0) ** 2 <= 1.05
        # Protect nose region
        nose_safe = ~((xs >= 530) & (xs <= 710) & (ys >= 840))
        mask = is_eye_ink & dist_ok & nose_safe
        # Slightly expand mask by 2px to kill JPEG/antialias maroon halo
        mask_img = Image.fromarray((mask * 255).astype(np.uint8), mode="L").filter(ImageFilter.MaxFilter(5))
        mask_dil = np.array(mask_img) > 128
        sub[mask_dil] = CREAM_FILL
        arr[y0:y1, x0:x1] = sub

    return Image.fromarray(arr, mode="RGBA")


def draw_worried_brow(draw: ImageDraw.ImageDraw, p0: tuple[float, float], pc: tuple[float, float], p1: tuple[float, float], width: int) -> None:
    """Draw a smooth rounded quadratic Bezier eyebrow via overlapping circles (zero miter artifacts)."""
    steps = 80
    r = width * 0.5
    for i in range(steps + 1):
        t = i / steps
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * pc[0] + t ** 2 * p1[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * pc[1] + t ** 2 * p1[1]
        draw.ellipse([x - r, y - r, x + r, y + r], fill=OUTLINE_MAROON)


def draw_sweat_drop(canvas: Image.Image, tip: tuple[float, float], center: tuple[float, float], radius: float, angle_deg: float, stroke: int) -> None:
    """Render a glossy cartoon teardrop sweat drop with thick maroon outline matching the skull."""
    cw, ch = canvas.size
    layer = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    # Build upright teardrop around origin then rotate and place
    w = int(radius * 5.2)
    h = int(radius * 6.0)
    cx, cy = w * 0.5, h * 0.60
    mask = Image.new("L", (w, h), 0)
    md = ImageDraw.Draw(mask)
    # Teardrop: circle at bottom + smooth curved tip at top
    md.ellipse([cx - radius, cy - radius, cx + radius, cy + radius], fill=255)
    pts = [
        (cx, cy - radius * 2.15),
        (cx + radius * 0.92, cy - radius * 0.25),
        (cx - radius * 0.92, cy - radius * 0.25),
    ]
    md.polygon(pts, fill=255)
    # Smooth join
    mask = mask.filter(ImageFilter.GaussianBlur(radius * 0.08)).point(lambda v: 255 if v >= 120 else 0)

    # Thick maroon outline via fast Gaussian dilation
    blurred = np.array(mask.filter(ImageFilter.GaussianBlur(stroke * 0.62)), dtype=np.float32)
    outline = Image.fromarray(np.clip((blurred - 10.0) / 14.0 * 255.0, 0, 255).astype(np.uint8), mode="L")

    drop = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    drop.paste(OUTLINE_MAROON, (0, 0), outline)

    # Sky-blue vertical gradient fill
    t = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None, None]
    t = np.broadcast_to(t, (h, w, 1))
    top_c = np.array(SWEAT_LIGHT[:3], dtype=np.float32)[None, None, :]
    bot_c = np.array(SWEAT_DARK[:3], dtype=np.float32)[None, None, :]
    rgb = np.clip(top_c * (1.0 - t) + bot_c * t, 0, 255).astype(np.uint8)
    alpha = np.full((h, w, 1), 255, dtype=np.uint8)
    fill = Image.fromarray(np.concatenate([rgb, alpha], axis=2), mode="RGBA")
    drop.paste(fill, (0, 0), mask)

    # Soft bright specular highlight inside left curve
    hd = ImageDraw.Draw(drop)
    hd.ellipse(
        [cx - radius * 0.56, cy - radius * 0.25, cx - radius * 0.14, cy + radius * 0.45],
        fill=(255, 255, 255, 225),
    )
    hd.ellipse(
        [cx - radius * 0.42, cy - radius * 0.72, cx - radius * 0.18, cy - radius * 0.46],
        fill=(255, 255, 255, 210),
    )

    drop = drop.rotate(angle_deg, resample=Image.Resampling.BICUBIC, expand=True)
    ox = int(center[0] - drop.size[0] * 0.5)
    oy = int(center[1] - drop.size[1] * 0.5)
    layer.alpha_composite(drop, (max(0, ox), max(0, oy)))
    canvas.alpha_composite(layer)


def trim_and_fit(rgba: Image.Image, target_size: int = 512, margin_ratio: float = 0.05) -> Image.Image:
    arr = np.array(rgba)
    ys, xs = np.where(arr[:, :, 3] > 20)
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    cropped = rgba.crop((x0, y0, x1, y1))
    inner = int(round(target_size * (1.0 - 2.0 * margin_ratio)))
    cw, ch = cropped.size
    scale = min(inner / cw, inner / ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
    canvas.paste(resized, ((target_size - nw) // 2, (target_size - nh) // 2), resized)
    return canvas


def build_icon() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    base = Image.open(BASE_PNG).convert("RGBA")
    # Pad canvas slightly on right/top so sweat drop sits comfortably beside skull without clipping
    pad_l, pad_t, pad_r, pad_b = 40, 20, 120, 20
    clean = erase_x_eyes(base)
    canvas = Image.new("RGBA", (clean.width + pad_l + pad_r, clean.height + pad_t + pad_b), (0, 0, 0, 0))
    canvas.alpha_composite(clean, (pad_l, pad_t))

    d = ImageDraw.Draw(canvas)
    ox, oy = pad_l, pad_t

    # Draw wide alarmed cartoon round eyes (aligned cleanly over original eye centers)
    eye_specs = [
        (392 + ox, 742 + oy, 150, 162, 418 + ox, 750 + oy),  # left eye (pupil slightly inward & lower)
        (854 + ox, 742 + oy, 150, 162, 828 + ox, 750 + oy),  # right eye (pupil slightly inward & lower)
    ]
    stroke_w = 36
    for ex, ey, rx, ry, px, py in eye_specs:
        # Outer maroon eye rim
        d.ellipse([ex - rx, ey - ry, ex + rx, ey + ry], fill=(255, 255, 255, 255), outline=OUTLINE_MAROON, width=stroke_w)
        # Subtle warm soft shadow arc at bottom inside eye for cartoon depth
        d.arc([ex - rx + stroke_w, ey - ry + stroke_w, ex + rx - stroke_w, ey + ry - stroke_w], start=20, end=160, fill=(236, 224, 214, 255), width=16)
        # Expressive panicked pupil with bright catchlight
        pr = 50
        d.ellipse([px - pr, py - pr, px + pr, py + pr], fill=OUTLINE_MAROON)
        d.ellipse([px - 24, py - 26, px + 4, py + 2], fill=(255, 255, 255, 255))

    # Draw smooth worried slanted eyebrows curving UP toward the center (zero miter spikes)
    draw_worried_brow(
        d,
        (256 + ox, 546 + oy),
        (366 + ox, 520 + oy),
        (490 + ox, 464 + oy),
        width=38,
    )
    draw_worried_brow(
        d,
        (990 + ox, 546 + oy),
        (880 + ox, 520 + oy),
        (756 + ox, 464 + oy),
        width=38,
    )

    # Glossy sky-blue cartoon sweat drop hovering cleanly outside upper-right cheek
    draw_sweat_drop(canvas, tip=(1212 + ox, 456 + oy), center=(1208 + ox, 580 + oy), radius=66, angle_deg=-16, stroke=34)

    final_512 = trim_and_fit(canvas, target_size=512, margin_ratio=0.04)
    final_512.save(OUT_PNG, format="PNG")
    print(f"SAVED {OUT_PNG}")

    # Build side-by-side comparison with official game icon on dark purple background
    comp = Image.new("RGBA", (1080, 560), (34, 18, 62, 255))
    ref = trim_and_fit(Image.open(REF_PNG).convert("RGBA"), target_size=480, margin_ratio=0.04)
    new_preview = final_512.resize((480, 480), Image.Resampling.LANCZOS)
    comp.alpha_composite(ref, (40, 40))
    comp.alpha_composite(new_preview, (560, 40))
    comp.save(COMPARE_PNG, format="PNG")
    print(f"COMPARE {COMPARE_PNG}")


def poll_op(headers: dict[str, str], op_path: str) -> dict:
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
    raise TimeoutError(f"Timed out: {op}")


def resolve_image_id(headers: dict[str, str], decal_id: str, poll_result: dict) -> str:
    for _ in range(4):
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
    for child_op in poll_result.get("metadata", {}).get("childOperations") or []:
        op = str(child_op).lstrip("/")
        if op.startswith("operations/"):
            op = "assets/v1/" + op
        resp = requests.get(f"{API_BASE}/{op}", headers=headers, timeout=30)
        if resp.ok:
            data = resp.json()
            resp_asset = str(data.get("response", {}).get("assetId") or "")
            if resp_asset.isdigit():
                return resp_asset
            m = re.search(r'ids\\*"\s*:\s*\[\s*\\*"(\d+)\\*"', json.dumps(data))
            if m:
                return m.group(1)
    return ""


def upload_emblem() -> None:
    api_key = os.environ.get("SIXCUBE_ROBLOX_OPENCLOUD_KEY") or os.environ.get("ROBLOX_API_KEY")
    if not api_key:
        raise RuntimeError("Missing SIXCUBE_ROBLOX_OPENCLOUD_KEY or ROBLOX_API_KEY")
    headers = {"x-api-key": api_key}
    manifest = json.loads(MANIFEST_PATH.read_text("utf-8")) if MANIFEST_PATH.is_file() else {}
    raw_bytes = OUT_PNG.read_bytes()
    sha = hashlib.sha256(raw_bytes).hexdigest()
    existing = manifest.get("icon_reconnect_emblem")
    if existing and existing.get("sha256") == sha and existing.get("imageId"):
        print(f"SKIP icon_reconnect_emblem: cached imageId={existing['imageId']}")
        return

    request_body = {
        "assetType": "Decal",
        "displayName": "ReconnectCartoonDemonIcon",
        "description": "Chibi cartoon panicked demon skull icon matching in-game sticker style",
        "creationContext": {"creator": {"groupId": GROUP_ID}},
    }
    with OUT_PNG.open("rb") as fh:
        resp = requests.post(
            f"{API_BASE}/assets/v1/assets",
            headers=headers,
            data={"request": json.dumps(request_body)},
            files={"fileContent": (OUT_PNG.name, fh, "image/png")},
            timeout=60,
        )
    resp.raise_for_status()
    op_path = resp.json().get("path")
    poll_result = poll_op(headers, op_path)
    decal_id = str(poll_result.get("response", {}).get("assetId") or "")
    image_id = resolve_image_id(headers, decal_id, poll_result)
    if not image_id.isdigit():
        raise RuntimeError(f"Could not resolve imageId for decalId={decal_id}")

    manifest["icon_reconnect_emblem"] = {
        "sha256": sha,
        "decalId": decal_id,
        "imageId": image_id,
        "assetUri": f"rbxassetid://{image_id}",
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"UPLOADED icon_reconnect_emblem: decalId={decal_id} imageId={image_id}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--build-only", action="store_true")
    parser.add_argument("--upload-only", action="store_true")
    args = parser.parse_args()
    if not args.upload_only:
        build_icon()
    if not args.build_only:
        upload_emblem()


if __name__ == "__main__":
    main()
