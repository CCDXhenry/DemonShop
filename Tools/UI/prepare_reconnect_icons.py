"""Prepare transparent-background Reconnect UI icons (512x512 RGBA) and idempotently upload to Roblox Open Cloud."""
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
from PIL import Image, ImageDraw, ImageFilter, ImageOps
import requests

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "ReconnectIcons"
RAW_DIR = OUT_DIR / "raw"
MANIFEST_PATH = OUT_DIR / "reconnect_icons_manifest.json"
EXISTING_DIAMOND_PNG = ROOT / "Assets" / "UI" / "Horror" / "icon_diamond_currency.png"
EXISTING_DIAMOND_MANIFEST = ROOT / "Assets" / "UI" / "Horror" / "diamond_currency_upload_manifest.json"
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"

ICONS = [
    ("icon_reconnect_emblem", "ReconnectEmblemIcon", "Demon reconnect crest emblem with glowing cyan-violet portal ring"),
    ("icon_reconnect_diamond", "ReconnectDiamondIcon", "Glowing cyan-blue-violet faceted diamond reward icon"),
    ("icon_reconnect_day", "ReconnectDayIcon", "Demon neon crescent moon and stars day counter icon"),
    ("icon_reconnect_coins", "ReconnectCoinsIcon", "Chunky gleaming gold coins stack icon"),
    ("icon_reconnect_timer", "ReconnectTimerIcon", "Glowing amber-gold hourglass countdown timer icon"),
]

OUTLINE_COLOR = (24, 14, 40, 255)


def make_linear_gradient_rgba(size: tuple[int, int], c_top: tuple[int, int, int], c_bot: tuple[int, int, int], horizontal: bool = False) -> Image.Image:
    w, h = size
    if horizontal:
        t = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :, None]
        t = np.broadcast_to(t, (h, w, 1))
    else:
        t = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None, None]
        t = np.broadcast_to(t, (h, w, 1))
    top = np.array(c_top, dtype=np.float32)[None, None, :]
    bot = np.array(c_bot, dtype=np.float32)[None, None, :]
    rgb = np.clip(top * (1.0 - t) + bot * t, 0, 255).astype(np.uint8)
    alpha = np.full((h, w, 1), 255, dtype=np.uint8)
    return Image.fromarray(np.concatenate([rgb, alpha], axis=2), mode="RGBA")


def composite_masked(canvas: Image.Image, fill: Image.Image, mask: Image.Image) -> None:
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    layer.paste(fill, (0, 0), mask)
    canvas.alpha_composite(layer)


def dilate_mask(mask: Image.Image, radius: float) -> Image.Image:
    """Fast smooth rounded morphological dilation using separable Gaussian blur + anti-aliased ramp."""
    blurred = np.array(mask.filter(ImageFilter.GaussianBlur(radius=radius * 0.65)), dtype=np.float32)
    out = np.clip((blurred - 10.0) / 14.0 * 255.0, 0, 255).astype(np.uint8)
    return Image.fromarray(out, mode="L")


def erode_mask(mask: Image.Image, radius: float) -> Image.Image:
    """Fast smooth morphological erosion via inverted dilation."""
    return ImageOps.invert(dilate_mask(ImageOps.invert(mask), radius))


def draw_gold_coin(canvas: Image.Image, cx: float, cy: float, rx: float, ry: float, thickness: float, tilt_deg: float = 0.0, front_star: bool = False) -> None:
    """Render a glossy cartoon 3D gold coin with dark purple ink outline."""
    cw, ch = canvas.size
    layer = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    stroke = 44

    # Side extrusion mask (cylinder thickness going downward)
    side_mask = Image.new("L", (cw, ch), 0)
    sd = ImageDraw.Draw(side_mask)
    sd.ellipse([cx - rx, cy - ry + thickness, cx + rx, cy + ry + thickness], fill=255)
    sd.rectangle([cx - rx, cy, cx + rx, cy + thickness], fill=255)

    # Top face mask
    top_mask = Image.new("L", (cw, ch), 0)
    td = ImageDraw.Draw(top_mask)
    td.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=255)

    # Combined dark ink silhouette (single fast blur dilation)
    combined_mask = Image.new("L", (cw, ch), 0)
    combined_mask.paste(255, (0, 0), side_mask)
    combined_mask.paste(255, (0, 0), top_mask)
    full_outline = dilate_mask(combined_mask, stroke)
    outline_fill = Image.new("RGBA", (cw, ch), OUTLINE_COLOR)
    composite_masked(layer, outline_fill, full_outline)

    # Rich warm orange-amber side wall gradient (horizontal shading gives cylindrical shine)
    side_grad = make_linear_gradient_rgba((cw, ch), (192, 100, 10), (255, 198, 42), horizontal=True)
    # Add dark bottom band
    side_dark = make_linear_gradient_rgba((cw, ch), (225, 128, 16), (168, 78, 8), horizontal=False)
    side_blended = Image.blend(side_grad, side_dark, 0.45)
    composite_masked(layer, side_blended, side_mask)

    # Subtle vertical coin edge ridges on side wall
    ridge_layer = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ridge_layer)
    for k in range(-5, 6):
        rx_pos = cx + (k / 6.0) * rx * 0.92
        rd.line([rx_pos, cy + ry * 0.45, rx_pos, cy + ry * 0.85 + thickness], fill=(122, 54, 6, 110), width=18)
    composite_masked(layer, ridge_layer, side_mask)

    # Glossy top face gradient (bright lemon gold to warm amber)
    top_grad = make_linear_gradient_rgba((cw, ch), (255, 240, 110), (248, 168, 22), horizontal=False)
    composite_masked(layer, top_grad, top_mask)

    # Outer rim ring
    rim_mask = Image.new("L", (cw, ch), 0)
    rmd = ImageDraw.Draw(rim_mask)
    rmd.ellipse([cx - rx * 0.80, cy - ry * 0.80, cx + rx * 0.80, cy + ry * 0.80], fill=255)
    inner_grad = make_linear_gradient_rgba((cw, ch), (228, 134, 14), (255, 206, 56), horizontal=False)
    composite_masked(layer, inner_grad, rim_mask)

    # Inner recessed face
    face_mask = Image.new("L", (cw, ch), 0)
    fd = ImageDraw.Draw(face_mask)
    fd.ellipse([cx - rx * 0.72, cy - ry * 0.72, cx + rx * 0.72, cy + ry * 0.72], fill=255)
    face_grad = make_linear_gradient_rgba((cw, ch), (255, 214, 62), (246, 158, 18), horizontal=False)
    composite_masked(layer, face_grad, face_mask)

    # Center star/diamond emboss on main face (no text/currency symbol)
    if front_star:
        star_layer = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        std = ImageDraw.Draw(star_layer)
        srx, sry = rx * 0.34, ry * 0.34
        pts = [
            (cx, cy - sry),
            (cx + srx * 0.32, cy - sry * 0.32),
            (cx + srx, cy),
            (cx + srx * 0.32, cy + sry * 0.32),
            (cx, cy + sry),
            (cx - srx * 0.32, cy + sry * 0.32),
            (cx - srx, cy),
            (cx - srx * 0.32, cy - sry * 0.32),
        ]
        # Shadow offset
        shadow_pts = [(x, y + 18) for x, y in pts]
        std.polygon(shadow_pts, fill=(184, 96, 8, 220))
        std.polygon(pts, fill=(255, 248, 170, 255))
        composite_masked(layer, star_layer, face_mask)

    # Bright glossy crescent highlight on upper-left of top rim
    hi_layer = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hi_layer)
    hd.arc(
        [cx - rx * 0.88, cy - ry * 0.88, cx + rx * 0.88, cy + ry * 0.88],
        start=196,
        end=278,
        fill=(255, 255, 232, 210),
        width=42,
    )
    # Specular glint oval
    hd.ellipse([cx - rx * 0.62, cy - ry * 0.56, cx - rx * 0.36, cy - ry * 0.32], fill=(255, 255, 245, 195))
    composite_masked(layer, hi_layer, top_mask)

    if tilt_deg != 0.0:
        layer = layer.rotate(tilt_deg, resample=Image.Resampling.BICUBIC, center=(cx, cy))
    canvas.alpha_composite(layer)


def render_coins_icon(out_path: Path) -> None:
    """4x supersampled glossy cartoon golden coins stack icon (zero green, thick #180E28 outline)."""
    s = 2048
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))

    # Back stack (slightly higher left)
    draw_gold_coin(canvas, cx=770, cy=1240, rx=410, ry=195, thickness=125)
    draw_gold_coin(canvas, cx=770, cy=1055, rx=410, ry=195, thickness=125)
    draw_gold_coin(canvas, cx=770, cy=870, rx=410, ry=195, thickness=125)
    draw_gold_coin(canvas, cx=770, cy=685, rx=410, ry=195, thickness=125, front_star=False)

    # Front upright-tilted gleaming hero coin
    front = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw_gold_coin(front, cx=1260, cy=1145, rx=455, ry=455, thickness=115, tilt_deg=-10, front_star=True)
    canvas.alpha_composite(front)

    # Tiny crisp sparkle star in top-right (warm gold/white)
    sp = ImageDraw.Draw(canvas)
    sx, sy, sr = 1605, 520, 120
    sp_pts = [
        (sx, sy - sr),
        (sx + sr * 0.28, sy - sr * 0.28),
        (sx + sr, sy),
        (sx + sr * 0.28, sy + sr * 0.28),
        (sx, sy + sr),
        (sx - sr * 0.28, sy + sr * 0.28),
        (sx - sr, sy),
        (sx - sr * 0.28, sy - sr * 0.28),
    ]
    sp.polygon(sp_pts, fill=(255, 250, 200, 255), outline=OUTLINE_COLOR, width=22)

    fitted = trim_and_fit(canvas, target_size=512, margin_ratio=0.06)
    fitted.save(out_path, format="PNG")


def render_timer_icon(out_path: Path) -> None:
    """4x supersampled glossy cartoon amber-gold hourglass icon with violet-slate caps."""
    s = 2048
    cx = s / 2
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))

    # Build combined glass bulbs silhouette
    glass_mask = Image.new("L", (s, s), 0)
    gd = ImageDraw.Draw(glass_mask)
    # Upper bulb polygon + rounded ellipse
    gd.pieslice([560, 440, 1488, 1080], start=0, end=180, fill=255)
    gd.rectangle([560, 420, 1488, 760], fill=255)
    # Lower bulb polygon + rounded ellipse
    gd.pieslice([560, 968, 1488, 1608], start=180, end=360, fill=255)
    gd.rectangle([560, 1288, 1488, 1628], fill=255)
    # Narrow waist neck
    gd.polygon([(830, 880), (1218, 880), (1092, 1024), (1218, 1168), (830, 1168), (956, 1024)], fill=255)
    gd.rectangle([948, 940, 1100, 1108], fill=255)
    glass_mask = glass_mask.filter(ImageFilter.GaussianBlur(14)).point(lambda v: 255 if v >= 128 else 0)

    # Top and bottom metallic violet-slate caps
    caps_mask = Image.new("L", (s, s), 0)
    cd = ImageDraw.Draw(caps_mask)
    cd.rounded_rectangle([430, 290, 1618, 465], radius=82, fill=255)
    cd.rounded_rectangle([430, 1583, 1618, 1758], radius=82, fill=255)

    # Thick dark outer ink outline for whole hourglass
    combined = Image.new("L", (s, s), 0)
    combined.paste(255, (0, 0), glass_mask)
    combined.paste(255, (0, 0), caps_mask)
    outline_mask = dilate_mask(combined, 46)
    composite_masked(canvas, Image.new("RGBA", (s, s), OUTLINE_COLOR), outline_mask)

    # Translucent cool-lavender glass interior
    glass_fill = make_linear_gradient_rgba((s, s), (120, 102, 186), (62, 46, 112), horizontal=True)
    composite_masked(canvas, glass_fill, glass_mask)

    # Soft inner dark glass edge shadow
    inner_glass = erode_mask(glass_mask, 28)
    glass_core = make_linear_gradient_rgba((s, s), (235, 226, 255), (156, 134, 212), horizontal=False)
    glass_core.putalpha(95)
    composite_masked(canvas, glass_core, inner_glass)

    # Glowing amber-gold sand inside upper & lower bulbs
    sand_mask = Image.new("L", (s, s), 0)
    snd = ImageDraw.Draw(sand_mask)
    # Upper sand cone (partially drained)
    snd.polygon([(655, 675), (1393, 675), (1056, 1020), (992, 1020)], fill=255)
    snd.ellipse([655, 635, 1393, 725], fill=255)
    # Falling stream
    snd.rectangle([1000, 960, 1048, 1420], fill=255)
    # Lower sand mound
    snd.polygon([(610, 1590), (1438, 1590), (1250, 1365), (1024, 1265), (798, 1365)], fill=255)
    snd.ellipse([610, 1520, 1438, 1630], fill=255)
    sand_grad = make_linear_gradient_rgba((s, s), (255, 242, 132), (255, 146, 28), horizontal=False)
    composite_masked(canvas, sand_grad, sand_mask)

    # Clamp sand cleanly inside inner glass
    sand_clipped = Image.new("L", (s, s), 0)
    sand_clipped.paste(sand_mask, (0, 0), inner_glass)
    # Redraw crisp bright top highlight on upper sand meniscus
    meniscus = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    md = ImageDraw.Draw(meniscus)
    md.ellipse([685, 648, 1363, 712], fill=(255, 250, 196, 220))
    composite_masked(canvas, meniscus, sand_clipped)

    # Crisp glass reflection arcs on left & right of upper/lower bulbs
    glint = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    gld = ImageDraw.Draw(glint)
    gld.arc([645, 510, 1403, 1005], start=132, end=176, fill=(255, 255, 255, 215), width=42)
    gld.arc([645, 1045, 1403, 1540], start=184, end=224, fill=(255, 255, 255, 165), width=32)
    gld.ellipse([705, 555, 765, 635], fill=(255, 255, 255, 220))
    composite_masked(canvas, glint, inner_glass)

    # Metallic violet-slate caps gradient + glossy bevel highlight
    cap_grad = make_linear_gradient_rgba((s, s), (156, 126, 226), (78, 52, 138), horizontal=False)
    composite_masked(canvas, cap_grad, caps_mask)

    cap_hi = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    chd = ImageDraw.Draw(cap_hi)
    chd.rounded_rectangle([472, 316, 1576, 372], radius=30, fill=(224, 206, 255, 155))
    chd.rounded_rectangle([472, 1609, 1576, 1665], radius=30, fill=(224, 206, 255, 145))
    # Subtle golden collar rings where caps meet glass
    chd.rounded_rectangle([518, 434, 1530, 464], radius=16, fill=(255, 208, 92, 230))
    chd.rounded_rectangle([518, 1584, 1530, 1614], radius=16, fill=(255, 208, 92, 230))
    composite_masked(canvas, cap_hi, caps_mask)

    fitted = trim_and_fit(canvas, target_size=512, margin_ratio=0.05)
    fitted.save(out_path, format="PNG")


def remove_chroma_backdrop(img: Image.Image) -> Image.Image:
    """Remove solid chroma-green (#00FF00) exterior and enclosed holes with gentle edge de-fringing."""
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

    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    diff = np.linalg.norm(rgb - bg_color, axis=2)
    # Green dominance catches JPEG-compressed #00FF00 and greenish fringes while sparing gold/cyan/violet.
    green_excess = g - np.maximum(r, b)
    bg_green_excess = float(bg_color[1] - max(bg_color[0], bg_color[2]))

    is_green_backdrop = bg_green_excess > 60.0
    if is_green_backdrop:
        cand_ext = (diff <= 95.0) & (green_excess >= 45.0)
        cand_hole = (diff <= 70.0) & (green_excess >= 65.0)
    else:
        cand_ext = diff <= 26.0
        cand_hole = diff <= 16.0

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
        if len(comp) >= 40:
            for py, px in comp:
                is_bg[py, px] = True

    alpha = np.full((h, w), 255, dtype=np.uint8)
    alpha[is_bg] = 0

    if is_green_backdrop:
        # Soft feather & green spill suppression within 2px of removed background
        bg_near = is_bg.copy()
        for _ in range(2):
            dil = bg_near.copy()
            dil[1:, :] |= bg_near[:-1, :]
            dil[:-1, :] |= bg_near[1:, :]
            dil[:, 1:] |= bg_near[:, :-1]
            dil[:, :-1] |= bg_near[:, 1:]
            bg_near = dil
        edge = bg_near & (~is_bg)
        spill = edge & (green_excess > 12.0)
        if np.any(spill):
            # Suppress green spill by clamping G down toward max(R, B)
            max_rb = np.maximum(r[spill], b[spill])
            rgb[:, :, 1][spill] = np.minimum(g[spill], max_rb + 6.0)
            # Soften strongly green edge pixels
            soft_t = np.clip((95.0 - green_excess[spill]) / 75.0, 0.0, 1.0)
            alpha[spill] = np.minimum(alpha[spill], (soft_t * 255.0).astype(np.uint8))

    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    out[:, :, 3] = alpha
    return Image.fromarray(out, mode="RGBA")


def trim_and_fit(rgba: Image.Image, target_size: int = 512, margin_ratio: float = 0.06) -> Image.Image:
    """Trim transparent margins and fit icon centered into a square transparent canvas."""
    arr = np.array(rgba)
    alpha = arr[:, :, 3]
    ys, xs = np.where(alpha > 16)
    if len(xs) == 0 or len(ys) == 0:
        raise ValueError("Image is completely transparent after backdrop removal")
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
    ox = (target_size - nw) // 2
    oy = (target_size - nh) // 2
    canvas.paste(resized, (ox, oy), resized)
    return canvas


def make_contact_sheet(paths: list[Path], out_path: Path) -> None:
    """Render a checkerboard preview contact sheet for quick visual inspection."""
    tile = 256
    pad = 16
    cols = len(paths)
    canvas = Image.new("RGBA", (cols * tile + (cols + 1) * pad, tile + 2 * pad), (32, 22, 54, 255))
    for i, path in enumerate(paths):
        x0 = pad + i * (tile + pad)
        y0 = pad
        # Draw subtle dark-purple checkerboard behind transparency
        for cy in range(0, tile, 16):
            for cx in range(0, tile, 16):
                c = (52, 38, 78, 255) if ((cx // 16 + cy // 16) % 2 == 0) else (38, 26, 60, 255)
                for py in range(cy, min(cy + 16, tile)):
                    canvas.paste(Image.new("RGBA", (min(16, tile - cx), 1), c), (x0 + cx, y0 + py))
        icon = Image.open(path).convert("RGBA").resize((tile, tile), Image.Resampling.LANCZOS)
        canvas.alpha_composite(icon, (x0, y0))
    canvas.save(out_path)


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


def process_all() -> list[Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    processed: list[Path] = []
    for key, _display, _desc in ICONS:
        dst = OUT_DIR / f"{key}.png"
        if key == "icon_reconnect_diamond":
            if not EXISTING_DIAMOND_PNG.is_file():
                raise FileNotFoundError(f"Missing existing diamond icon: {EXISTING_DIAMOND_PNG}")
            img = Image.open(EXISTING_DIAMOND_PNG).convert("RGBA")
            fitted = trim_and_fit(img, target_size=512, margin_ratio=0.06)
            fitted.save(dst, format="PNG")
            print(f"REUSED {key}: {EXISTING_DIAMOND_PNG.name} -> {dst.name}")
        elif key == "icon_reconnect_coins":
            render_coins_icon(dst)
            print(f"RENDERED {key}: 4x supersampled vector -> {dst.name}")
        elif key == "icon_reconnect_timer":
            render_timer_icon(dst)
            print(f"RENDERED {key}: 4x supersampled vector -> {dst.name}")
        else:
            candidates = list(RAW_DIR.glob(f"{key}.*"))
            if not candidates:
                raise FileNotFoundError(f"Missing raw image for {key} in {RAW_DIR}")
            src = candidates[0]
            img = Image.open(src)
            cutout = remove_chroma_backdrop(img)
            fitted = trim_and_fit(cutout, target_size=512, margin_ratio=0.06)
            fitted.save(dst, format="PNG")
            print(f"PROCESSED {key}: {src.name} -> {dst.name}")
        processed.append(dst)
    sheet = OUT_DIR / "_preview_sheet.png"
    make_contact_sheet(processed, sheet)
    print(f"PREVIEW_SHEET: {sheet}")
    return processed


def upload_all() -> None:
    api_key = os.environ.get("SIXCUBE_ROBLOX_OPENCLOUD_KEY") or os.environ.get("ROBLOX_API_KEY")
    if not api_key:
        raise RuntimeError("Missing SIXCUBE_ROBLOX_OPENCLOUD_KEY or ROBLOX_API_KEY")
    headers = {"x-api-key": api_key}
    manifest = json.loads(MANIFEST_PATH.read_text("utf-8")) if MANIFEST_PATH.is_file() else {}

    for key, display_name, desc in ICONS:
        if key == "icon_reconnect_diamond":
            existing_data = json.loads(EXISTING_DIAMOND_MANIFEST.read_text("utf-8"))
            d_entry = existing_data["icon_diamond_currency"]
            manifest[key] = {
                "sha256": d_entry["sha256"],
                "decalId": d_entry["decalId"],
                "imageId": d_entry["imageAssetId"],
                "assetUri": d_entry["uri"],
                "reusedFrom": "Assets/UI/Horror/icon_diamond_currency.png",
            }
            MANIFEST_PATH.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
            print(f"REUSED {key}: imageId={d_entry['imageAssetId']}")
            continue
        png_path = OUT_DIR / f"{key}.png"
        if not png_path.is_file():
            raise FileNotFoundError(f"Missing processed PNG: {png_path}")
        raw_bytes = png_path.read_bytes()
        sha = hashlib.sha256(raw_bytes).hexdigest()
        existing = manifest.get(key)
        if existing and existing.get("sha256") == sha and existing.get("imageId"):
            print(f"SKIP {key}: cached imageId={existing['imageId']}")
            continue

        request_body = {
            "assetType": "Decal",
            "displayName": display_name,
            "description": desc,
            "creationContext": {"creator": {"groupId": GROUP_ID}},
        }
        with png_path.open("rb") as fh:
            resp = requests.post(
                f"{API_BASE}/assets/v1/assets",
                headers=headers,
                data={"request": json.dumps(request_body)},
                files={"fileContent": (png_path.name, fh, "image/png")},
                timeout=60,
            )
        resp.raise_for_status()
        op_data = resp.json()
        op_path = op_data.get("path")
        if not op_path:
            raise RuntimeError(f"No operation path returned for {key}: {op_data}")
        poll_result = poll_op(headers, op_path)
        decal_id = str(poll_result.get("response", {}).get("assetId") or "")
        if not decal_id.isdigit():
            raise RuntimeError(f"Invalid decalId for {key}: {poll_result}")
        image_id = resolve_image_id(headers, decal_id, poll_result)
        if not image_id.isdigit():
            raise RuntimeError(f"Could not resolve imageId for {key} (decalId={decal_id}): {poll_result}")

        manifest[key] = {
            "sha256": sha,
            "decalId": decal_id,
            "imageId": image_id,
            "assetUri": f"rbxassetid://{image_id}",
        }
        MANIFEST_PATH.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        print(f"UPLOADED {key}: decalId={decal_id} imageId={image_id}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--process-only", action="store_true")
    parser.add_argument("--upload-only", action="store_true")
    args = parser.parse_args()
    if not args.upload_only:
        process_all()
    if not args.process_only:
        upload_all()


if __name__ == "__main__":
    main()
