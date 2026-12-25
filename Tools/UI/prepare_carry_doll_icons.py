"""Generate (procedural SDF or cut out from magenta backdrop) Normal/Gold/Diamond carry doll icons, preview, and upload to Roblox Open Cloud."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import requests

import prepare_carry_tool_icons as base

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets" / "UI" / "CarryDollIcons"
UPLOAD_MANIFEST = OUT_DIR / "carry_doll_icons_upload_manifest.json"
GROUP_ID = base.GROUP_ID
API_BASE = base.API_BASE

SPECS: list[dict[str, str]] = [
    {
        "key": "icon_doll_normal",
        "title": "NORMAL",
        "display_name": "DemonShop_CarryDoll_Normal_v3",
        "description": "Lying supine carry stack HUD icon rendered from actual WhiteR15-People mannequin",
    },
    {
        "key": "icon_doll_gold",
        "title": "GOLD",
        "display_name": "DemonShop_CarryDoll_Gold_v3",
        "description": "Lying supine carry stack HUD icon rendered from actual WhiteR15-Gold mannequin",
    },
    {
        "key": "icon_doll_diamond",
        "title": "DIAMOND",
        "display_name": "DemonShop_CarryDoll_Diamond_v3",
        "description": "Lying supine carry stack HUD icon rendered from actual WhiteR15-Diamond mannequin",
    },
]

RUNE_SPECS: list[dict[str, str]] = [
    {
        "key": "icon_rune_painting",
        "title": "PAINTING",
        "display_name": "DemonShop_CarryRune_Painting_v1",
        "description": "Chest overlay icon for in-progress demonic rune on carried doll",
    },
    {
        "key": "icon_rune_painted",
        "title": "PAINTED",
        "display_name": "DemonShop_CarryRune_Painted_v1",
        "description": "Chest overlay icon for completed glowing demonic rune on carried doll",
    },
]


def _smin(a: np.ndarray, b: np.ndarray, k: float) -> np.ndarray:
    """Polynomial smooth minimum for organic plush silhouette blending."""
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1.0 - h) + a * h - k * h * (1.0 - h)


def _sd_circle(px: np.ndarray, py: np.ndarray, cx: float, cy: float, r: float) -> np.ndarray:
    return np.hypot(px - cx, py - cy) - r


def _sd_ellipse(px: np.ndarray, py: np.ndarray, cx: float, cy: float, rx: float, ry: float) -> np.ndarray:
    qx = (px - cx) / rx
    qy = (py - cy) / ry
    k0 = np.hypot(qx, qy)
    k1 = np.hypot(qx / rx, qy / ry)
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)


def _sd_capsule(px: np.ndarray, py: np.ndarray, ax: float, ay: float, bx: float, by: float, r: float) -> np.ndarray:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = max(bax * bax + bay * bay, 1e-6)
    h = np.clip((pax * bax + pay * bay) / denom, 0.0, 1.0)
    return np.hypot(pax - bax * h, pay - bay * h) - r


def _sd_round_box(px: np.ndarray, py: np.ndarray, cx: float, cy: float, hx: float, hy: float, r: float) -> np.ndarray:
    dx = np.abs(px - cx) - hx + r
    dy = np.abs(py - cy) - hy + r
    return np.hypot(np.maximum(dx, 0.0), np.maximum(dy, 0.0)) + np.minimum(np.maximum(dx, dy), 0.0) - r


def _rot(px: np.ndarray, py: np.ndarray, cx: float, cy: float, deg: float) -> tuple[np.ndarray, np.ndarray]:
    rad = math.radians(deg)
    c, s = math.cos(rad), math.sin(rad)
    dx, dy = px - cx, py - cy
    return cx + dx * c + dy * s, cy - dx * s + dy * c


def _smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / max(edge1 - edge0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _alpha_over(dst: np.ndarray, src_rgb: np.ndarray, src_a: np.ndarray) -> np.ndarray:
    """Composite straight-alpha layer src over dst RGBA (float32 0..1)."""
    a = np.clip(src_a, 0.0, 1.0)
    out = dst.copy()
    out_a = a + dst[:, :, 3] * (1.0 - a)
    safe_a = np.maximum(out_a, 1e-6)
    for c in range(3):
        out[:, :, c] = (src_rgb[:, :, c] * a + dst[:, :, c] * dst[:, :, 3] * (1.0 - a)) / safe_a
    out[:, :, 3] = out_a
    return out


def _draw_plush_doll(variant: str, size: int = 512, supersample: int = 4) -> Image.Image:
    """Render a stylized cute chibi ragdoll icon using SDF shading at high supersampling."""
    res = size * supersample
    lin = np.linspace(-1.0, 1.0, res, dtype=np.float32)
    gx, gy = np.meshgrid(lin, lin)
    # Apply gentle playful tilt to entire doll
    px, py = _rot(gx, gy, 0.0, 0.12, -5.0)

    # Head tilted slightly more for lively ragdoll charm
    hx, hy = _rot(px, py, 0.0, -0.22, -4.0)

    # Silhouette SDFs (normalized -1..1 space)
    d_head = _sd_ellipse(hx, hy, 0.0, -0.26, 0.44, 0.40)
    d_torso = _sd_round_box(px, py, 0.0, 0.30, 0.27, 0.26, 0.16)
    d_belly = _sd_circle(px, py, 0.0, 0.33, 0.255)
    d_body = _smin(d_torso, d_belly, 0.08)

    d_arm_l = _sd_capsule(px, py, -0.23, 0.16, -0.50, 0.30, 0.125)
    d_arm_r = _sd_capsule(px, py, 0.23, 0.16, 0.50, 0.26, 0.125)
    d_leg_l = _sd_capsule(px, py, -0.13, 0.52, -0.17, 0.72, 0.12)
    d_leg_r = _sd_capsule(px, py, 0.13, 0.52, 0.17, 0.72, 0.12)

    d_limbs = np.minimum(np.minimum(d_arm_l, d_arm_r), np.minimum(d_leg_l, d_leg_r))
    d_all = _smin(d_head, _smin(d_body, d_limbs, 0.065), 0.055)

    # Estimate surface normal from head/body combined height field for soft 3D volume
    def _part_height(d: np.ndarray, radius: float) -> np.ndarray:
        t = np.clip(-d / radius, 0.0, 1.0)
        return np.sqrt(np.clip(1.0 - (1.0 - t) ** 2, 0.0, 1.0))

    h_head = _part_height(d_head, 0.42)
    h_body = _part_height(d_body, 0.30)
    h_limbs = _part_height(d_limbs, 0.14) * 0.85
    height = np.maximum(np.maximum(h_head, h_body), h_limbs)

    # Smooth spatial gradients for lighting
    dy, dx = np.gradient(height)
    scale_n = res * 0.22
    nx = -dx * scale_n
    ny = -dy * scale_n
    nz = np.ones_like(nx)
    nlen = np.sqrt(nx * nx + ny * ny + nz * nz)
    nx /= nlen
    ny /= nlen
    nz /= nlen

    # Key light from upper-left front
    lx, ly, lz = -0.38, -0.58, 0.72
    ll = math.sqrt(lx * lx + ly * ly + lz * lz)
    lx, ly, lz = lx / ll, ly / ll, lz / ll
    ndotl = np.clip(nx * lx + ny * ly + nz * lz, 0.0, 1.0)

    # Soft half-vector specular
    vx, vy, vz = 0.0, 0.0, 1.0
    hx_v, hy_v, hz_v = lx + vx, ly + vy, lz + vz
    hl = math.sqrt(hx_v * hx_v + hy_v * hy_v + hz_v * hz_v)
    ndoth = np.clip((nx * hx_v + ny * hy_v + nz * hz_v) / hl, 0.0, 1.0)
    rim = np.clip(1.0 - nz, 0.0, 1.0)

    # Color palettes matching WhiteBodyData (#EAEFF9 / #FFAA00 / #8CDFF4)
    outline_col = np.array([0x22, 0x14, 0x33], dtype=np.float32) / 255.0
    if variant == "normal":
        c_shadow = np.array([0xB4, 0xC4, 0xDF], dtype=np.float32) / 255.0
        c_mid = np.array([0xEA, 0xEF, 0xF9], dtype=np.float32) / 255.0
        c_high = np.array([0xFF, 0xFF, 0xFF], dtype=np.float32) / 255.0
        c_rim = np.array([0xD4, 0xE2, 0xF7], dtype=np.float32) / 255.0
        inner_line_col = np.array([0x7F, 0x90, 0xB2], dtype=np.float32) / 255.0
        cheek_col = np.array([0xFF, 0xA8, 0xBE], dtype=np.float32) / 255.0
    elif variant == "gold":
        c_shadow = np.array([0xBD, 0x5A, 0x00], dtype=np.float32) / 255.0
        c_mid = np.array([0xFF, 0xB4, 0x12], dtype=np.float32) / 255.0
        c_high = np.array([0xFF, 0xF5, 0xA0], dtype=np.float32) / 255.0
        c_rim = np.array([0xFF, 0xDE, 0x55], dtype=np.float32) / 255.0
        inner_line_col = np.array([0x99, 0x48, 0x00], dtype=np.float32) / 255.0
        cheek_col = np.array([0xFF, 0x7A, 0x1A], dtype=np.float32) / 255.0
    else:  # diamond
        c_shadow = np.array([0x2B, 0x8F, 0xBD], dtype=np.float32) / 255.0
        c_mid = np.array([0x8C, 0xDF, 0xF4], dtype=np.float32) / 255.0
        c_high = np.array([0xF2, 0xFD, 0xFF], dtype=np.float32) / 255.0
        c_rim = np.array([0xC8, 0xF4, 0xFF], dtype=np.float32) / 255.0
        inner_line_col = np.array([0x26, 0x78, 0xA6], dtype=np.float32) / 255.0
        cheek_col = np.array([0x5B, 0xC8, 0xF5], dtype=np.float32) / 255.0

    # Base tonal shading with vertical warmth gradient
    vert = np.clip((0.7 - py) / 1.4, 0.0, 1.0)
    shade_t = np.clip(0.25 + 0.62 * ndotl + 0.20 * vert, 0.0, 1.0)
    rgb = np.zeros((res, res, 3), dtype=np.float32)
    low_m = shade_t < 0.62
    t1 = np.clip(shade_t / 0.62, 0.0, 1.0)
    t2 = np.clip((shade_t - 0.62) / 0.38, 0.0, 1.0)
    for c in range(3):
        lo = c_shadow[c] * (1.0 - t1) + c_mid[c] * t1
        hi = c_mid[c] * (1.0 - t2) + c_high[c] * t2
        rgb[:, :, c] = np.where(low_m, lo, hi)

    # Subtle ambient occlusion crease under the chin (head overlaps body)
    chin_ao = np.clip(1.0 - _smoothstep(-0.08, 0.08, d_head) * 1.0, 0.0, 1.0)
    neck_band = np.exp(-((py - 0.08) / 0.085) ** 2) * np.exp(-(px / 0.32) ** 2)
    ao_mask = np.clip(chin_ao * 0.22 + neck_band * 0.24, 0.0, 0.35) * (d_head > 0.0)
    for c in range(3):
        rgb[:, :, c] = rgb[:, :, c] * (1.0 - ao_mask) + c_shadow[c] * ao_mask

    # Crisp rim light inside edge
    rim_band = (rim ** 2.4) * (1.0 - _smoothstep(-0.09, 0.0, d_all)) * 0.35
    for c in range(3):
        rgb[:, :, c] = rgb[:, :, c] * (1.0 - rim_band) + c_rim[c] * rim_band

    # Variant-specific material polish
    if variant == "gold":
        # Diagonal polished metallic reflection bands
        stripe1 = np.exp(-(((px + py * 0.72) + 0.14) / 0.09) ** 2)
        stripe2 = np.exp(-(((px + py * 0.72) - 0.18) / 0.045) ** 2)
        metal_band = np.clip(stripe1 * 0.42 + stripe2 * 0.28, 0.0, 0.55)
        spec_glint = (ndoth ** 18) * 0.75 + (ndoth ** 4) * 0.18
        total_hi = np.clip(metal_band + spec_glint, 0.0, 0.90)
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - total_hi) + c_high[c] * total_hi
    elif variant == "diamond":
        # Crisp angular crystal facets across head & torso
        f1 = ((hx * 1.1 + hy * 0.9) > -0.20).astype(np.float32)
        f2 = ((hx * 0.9 - hy * 1.2) > 0.18).astype(np.float32)
        f3 = ((px * 1.2 + py * 0.8) > 0.26).astype(np.float32)
        f4 = ((px * 0.8 - py * 1.0) > -0.10).astype(np.float32)
        f5 = (np.abs(hx + 0.06) + np.abs(hy + 0.28) * 0.85 < 0.28).astype(np.float32)
        facet_val = np.clip(0.14 * f1 + 0.12 * f2 - 0.16 * f3 + 0.10 * f4 + 0.22 * f5, -0.25, 0.48)
        for c in range(3):
            target = c_high[c] if c >= 0 else c_shadow[c]
            rgb[:, :, c] = np.where(
                facet_val >= 0,
                rgb[:, :, c] * (1.0 - facet_val) + target * facet_val,
                rgb[:, :, c] * (1.0 + facet_val * 0.75) + c_shadow[c] * (-facet_val * 0.75),
            )
        spec_glint = (ndoth ** 26) * 0.85
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - spec_glint) + c_high[c] * spec_glint
    else:
        # Soft matte cotton top sheen
        soft_sheen = (ndoth ** 5) * 0.28
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - soft_sheen) + c_high[c] * soft_sheen

    # Composite outer stroke + fill
    aa = 2.6 / res
    outline_w = 0.056
    fill_a = 1.0 - _smoothstep(-aa, aa, d_all)
    full_a = 1.0 - _smoothstep(outline_w - aa, outline_w + aa, d_all)

    canvas = np.zeros((res, res, 4), dtype=np.float32)
    # Draw outer dark cartoon outline
    out_rgb = np.broadcast_to(outline_col, (res, res, 3)).copy()
    canvas = _alpha_over(canvas, out_rgb, full_a)
    # Draw shaded interior fill
    canvas = _alpha_over(canvas, np.clip(rgb, 0.0, 1.0), fill_a)

    # Subtle internal head-over-body separation arc under chin (makes chibi proportions super clear)
    chin_line = np.abs(d_head)
    chin_mask = (
        (1.0 - _smoothstep(0.008, 0.016, chin_line))
        * _smoothstep(-0.08, 0.08, hy)
        * (1.0 - _smoothstep(0.16, 0.25, np.abs(hx)))
    )
    chin_rgb = np.broadcast_to(inner_line_col, (res, res, 3)).copy()
    canvas = _alpha_over(canvas, chin_rgb, chin_mask * 0.60 * fill_a)

    # Cute inner arm seams so limbs read cleanly
    for ax_c, ay_c, flip in ((-0.265, 0.24, -1.0), (0.265, 0.23, 1.0)):
        seam = _sd_capsule(px, py, ax_c, ay_c - 0.08, ax_c + flip * 0.015, ay_c + 0.09, 0.012)
        seam_a = (1.0 - _smoothstep(-aa, aa, seam)) * 0.35 * fill_a
        canvas = _alpha_over(canvas, np.broadcast_to(inner_line_col, (res, res, 3)).copy(), seam_a)

    # Cute head highlight ovals
    for ox, oy, rx, ry, rot_d, alpha_h in (
        (-0.17, -0.49, 0.095, 0.048, -28.0, 0.72 if variant != "normal" else 0.65),
        (-0.27, -0.39, 0.036, 0.026, -18.0, 0.65),
        (-0.11, 0.21, 0.058, 0.034, -22.0, 0.45 if variant != "normal" else 0.30),
    ):
        rx_p, ry_p = _rot(hx if oy < 0 else px, hy if oy < 0 else py, ox, oy, rot_d)
        d_hi = _sd_ellipse(rx_p, ry_p, ox, oy, rx, ry)
        hi_a = (1.0 - _smoothstep(-aa * 2.0, aa * 2.0, d_hi)) * alpha_h * fill_a
        canvas = _alpha_over(canvas, np.broadcast_to(c_high, (res, res, 3)).copy(), hi_a)

    # Cute blush cheeks
    for bx in (-0.215, 0.215):
        d_chk = _sd_ellipse(hx, hy, bx, -0.175, 0.068, 0.040)
        chk_a = (1.0 - _smoothstep(-0.022, 0.022, d_chk)) * (0.48 if variant == "normal" else 0.34) * fill_a
        canvas = _alpha_over(canvas, np.broadcast_to(cheek_col, (res, res, 3)).copy(), chk_a)

    # Friendly tiny button-style eyes (super readable even at 44~64px stack size)
    for ex in (-0.135, 0.135):
        d_eye = _sd_ellipse(hx, hy, ex, -0.245, 0.044, 0.052)
        eye_a = (1.0 - _smoothstep(-aa, aa, d_eye)) * fill_a
        canvas = _alpha_over(canvas, out_rgb, eye_a)
        # Eye sparkle dot
        d_sp = _sd_circle(hx, hy, ex - 0.015, -0.264, 0.017)
        sp_a = (1.0 - _smoothstep(-aa, aa, d_sp)) * 0.95 * fill_a
        canvas = _alpha_over(canvas, np.ones((res, res, 3), dtype=np.float32), sp_a)

    # Small stitched smile arc
    sm_r = np.hypot(hx, hy + 0.24)
    d_smile = np.abs(sm_r - 0.088) - 0.013
    smile_a = (1.0 - _smoothstep(-aa, aa, d_smile)) * _smoothstep(-0.20, -0.17, hy) * (1.0 - _smoothstep(0.065, 0.085, np.abs(hx))) * 0.92 * fill_a
    canvas = _alpha_over(canvas, out_rgb, smile_a)

    # Convert to PIL image and overlay crisp vector accents (stitches / specular stars / facet lines)
    img_hi = Image.fromarray(np.round(np.clip(canvas, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGBA")
    overlay = Image.new("RGBA", (res, res), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)

    def _to_px(x: float, y: float) -> tuple[float, float]:
        # Invert doll tilt (-5 deg) for overlay points in local doll coords
        rad = math.radians(5.0)
        c, s = math.cos(rad), math.sin(rad)
        gx_p = c * x + s * (y - 0.12)
        gy_p = -s * x + c * (y - 0.12) + 0.12
        return ((gx_p + 1.0) * 0.5 * res, (gy_p + 1.0) * 0.5 * res)

    def _draw_sparkle(cx: float, cy: float, outer_r: float, inner_r: float, fill_rgba: tuple[int, int, int, int]) -> None:
        pts = []
        for k in range(8):
            ang = math.radians(k * 45.0)
            rad = outer_r if k % 2 == 0 else inner_r
            pts.append(_to_px(cx + math.cos(ang) * rad, cy + math.sin(ang) * rad))
        od.polygon(pts, fill=fill_rgba)

    if variant == "normal":
        # Cute plush X-stitch patch lines on chest
        sw = max(4, int(res * 0.0085))
        sc = (124, 140, 174, 215)
        for sx, sy, srad in ((-0.09, 0.28, 0.042), (0.09, 0.36, 0.036)):
            od.line([_to_px(sx - srad, sy - srad), _to_px(sx + srad, sy + srad)], fill=sc, width=sw)
            od.line([_to_px(sx + srad, sy - srad), _to_px(sx - srad, sy + srad)], fill=sc, width=sw)
        # Subtle belly patch seam dashes
        od.line([_to_px(-0.08, 0.50), _to_px(-0.03, 0.51)], fill=sc, width=sw)
        od.line([_to_px(0.03, 0.51), _to_px(0.08, 0.50)], fill=sc, width=sw)
    elif variant == "gold":
        # Crisp glossy gold star glints inside silhouette
        _draw_sparkle(0.24, -0.44, 0.095, 0.024, (255, 252, 204, 240))
        _draw_sparkle(-0.29, 0.28, 0.068, 0.018, (255, 250, 190, 225))
        _draw_sparkle(0.14, 0.36, 0.056, 0.015, (255, 255, 220, 220))
    else:  # diamond
        # Crisp geometric facet lines + bright ice-white crystal glints
        lw = max(3, int(res * 0.006))
        lc = (242, 253, 255, 195)
        dc = (40, 128, 172, 130)
        head_facets = [
            ((-0.24, -0.46), (-0.06, -0.58), lc),
            ((-0.06, -0.58), (0.18, -0.48), lc),
            ((0.18, -0.48), (0.28, -0.24), dc),
            ((-0.06, -0.58), (0.04, -0.34), lc),
            ((-0.28, -0.20), (-0.12, -0.02), dc),
            ((0.08, 0.16), (-0.16, 0.32), lc),
            ((-0.16, 0.32), (0.06, 0.52), dc),
            ((0.08, 0.16), (0.22, 0.38), dc),
        ]
        for p0, p1, col in head_facets:
            od.line([_to_px(*p0), _to_px(*p1)], fill=col, width=lw)
        _draw_sparkle(0.21, -0.46, 0.095, 0.022, (255, 255, 255, 245))
        _draw_sparkle(-0.24, 0.24, 0.070, 0.018, (238, 253, 255, 235))
        _draw_sparkle(0.06, 0.26, 0.055, 0.014, (255, 255, 255, 230))

    combined = Image.alpha_composite(img_hi, overlay)
    return base.trim_and_fit(combined, target_size=size, margin_ratio=0.06)


def trim_and_fit_rect(
    img: Image.Image,
    target_w: int = 512,
    target_h: int = 512,
    margin_ratio: float = 0.06,
) -> Image.Image:
    """Trim transparent margins and center-fit foreground into target_w x target_h."""
    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.uint8)
    alpha = arr[:, :, 3]
    ys, xs = np.where(alpha > 12)
    if ys.size == 0:
        return Image.new("RGBA", (target_w, target_h), (0, 0, 0, 0))
    crop = rgba.crop((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
    cw, ch = crop.size
    avail_w = max(1, int(round(target_w * (1.0 - 2.0 * margin_ratio))))
    avail_h = max(1, int(round(target_h * (1.0 - 2.0 * margin_ratio))))
    scale = min(avail_w / max(1, cw), avail_h / max(1, ch))
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = crop.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (target_w, target_h), (0, 0, 0, 0))
    canvas.paste(resized, ((target_w - nw) // 2, (target_h - nh) // 2), resized)
    return canvas


def build_preview(outputs: dict[str, Path], preview_path: Path) -> None:
    """Render a 1x3 preview on dark purple cards plus a mini stacked HUD mockup."""
    sample = Image.open(outputs[SPECS[0]["key"]])
    iw, ih = sample.size
    aspect = ih / max(1, iw)
    card_w, card_h = 340, max(260, int(round(300 * aspect)) + 110)
    stack_w = 240
    stack_h = max(card_h, 360)
    pad = 24
    canvas_w = pad * 5 + card_w * 3 + stack_w
    canvas_h = pad * 2 + stack_h
    canvas = Image.new("RGBA", (canvas_w, canvas_h), (24, 16, 38, 255))
    draw = ImageDraw.Draw(canvas)

    try:
        font_title = ImageFont.truetype("arialbd.ttf", 22)
    except OSError:
        font_title = ImageFont.load_default()

    disp_w = 296
    disp_h = max(1, int(round(disp_w * aspect)))
    for idx, spec in enumerate(SPECS):
        x0 = pad + idx * (card_w + pad)
        y0 = pad
        x1 = x0 + card_w
        y1 = y0 + stack_h
        draw.rounded_rectangle(
            (x0, y0, x1, y1),
            radius=20,
            fill=(46, 31, 71, 255),
            outline=(138, 98, 210, 255),
            width=4,
        )
        draw.text((x0 + 20, y0 + 18), spec["title"], fill=(255, 255, 255, 255), font=font_title)
        icon = Image.open(outputs[spec["key"]]).convert("RGBA").resize((disp_w, disp_h), Image.Resampling.LANCZOS)
        canvas.paste(icon, (x0 + (card_w - disp_w) // 2, y0 + 56 + (stack_h - 68 - disp_h) // 2), icon)

    # Stacked preview column matching horizontal lying CarryStackFrame (112x62, step 22)
    sx0 = pad * 4 + card_w * 3
    draw.rounded_rectangle(
        (sx0, pad, sx0 + stack_w, pad + stack_h),
        radius=20,
        fill=(32, 24, 48, 255),
        outline=(108, 78, 170, 255),
        width=3,
    )
    draw.text((sx0 + 20, pad + 18), "STACK PREVIEW", fill=(255, 224, 96, 255), font=font_title)
    order = ["icon_doll_normal", "icon_doll_gold", "icon_doll_normal", "icon_doll_diamond", "icon_doll_gold"]
    sw = 148
    sh = max(1, int(round(sw * aspect)))
    step_y = 28 if aspect < 0.75 else 32
    base_y = pad + stack_h - sh - 36
    for i, key in enumerate(order):
        icon = Image.open(outputs[key]).convert("RGBA").resize((sw, sh), Image.Resampling.LANCZOS)
        ang = (1 if (i + 1) % 2 == 0 else -1) * (2.0 + (i % 3) * 0.75)
        ox = 4 if (i + 1) % 2 == 0 else -4
        rot_icon = icon.rotate(-ang, resample=Image.Resampling.BICUBIC, expand=True)
        ix = sx0 + (stack_w - rot_icon.width) // 2 + ox
        iy = base_y - i * step_y - (rot_icon.height - sh) // 2
        canvas.paste(rot_icon, (ix, iy), rot_icon)

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(preview_path, format="PNG")
    print(f"[PREVIEW] Saved -> {preview_path}")


def _draw_rune_overlay(variant: str, size: int = 512, supersample: int = 4) -> Image.Image:
    """Render classic demonic crimson-purple chest rune overlay (painting vs painted) with 4x supersampling."""
    res = size * supersample
    lin = np.linspace(-1.0, 1.0, res, dtype=np.float32)
    px, py = np.meshgrid(lin, lin)
    r = np.hypot(px, py)
    theta = np.arctan2(py, px)  # -pi..pi

    def _sd_segment(ax: float, ay: float, bx: float, by: float) -> np.ndarray:
        pax, pay = px - ax, py - ay
        bax, bay = bx - ax, by - ay
        denom = max(bax * bax + bay * bay, 1e-6)
        h = np.clip((pax * bax + pay * bay) / denom, 0.0, 1.0)
        return np.hypot(pax - bax * h, pay - bay * h)

    def _sd_arc_dash(radius: float, start_deg: float, end_deg: float, dash_count: int = 0, duty: float = 0.62) -> np.ndarray:
        ang_deg = (np.degrees(theta) + 360.0) % 360.0
        span = (end_deg - start_deg) % 360.0
        if span == 0.0:
            span = 360.0
        rel = (ang_deg - start_deg) % 360.0
        in_span = rel <= span
        ring_d = np.abs(r - radius)
        # Compute distance to arc endpoints for smooth rounded caps
        s_rad, e_rad = math.radians(start_deg), math.radians(end_deg)
        d_s = np.hypot(px - math.cos(s_rad) * radius, py - math.sin(s_rad) * radius)
        d_e = np.hypot(px - math.cos(e_rad) * radius, py - math.sin(e_rad) * radius)
        base_d = np.where(in_span, ring_d, np.minimum(d_s, d_e)) if span < 359.9 else ring_d
        if dash_count > 0:
            step = span / dash_count
            local_t = (rel % step) / step
            in_dash = in_span & (local_t <= duty)
            # Round dash ends approximately via radial/angular mask
            dash_edge_dist = np.where(
                in_dash,
                0.0,
                np.minimum(local_t - duty, 1.0 - local_t) * math.radians(step) * radius,
            )
            return np.hypot(base_d, np.maximum(dash_edge_dist, 0.0))
        return base_d

    # Inverted pentagram vertices (classic demonic sigil, pointing down at bottom)
    pts: list[tuple[float, float]] = []
    star_r = 0.64
    for k in range(5):
        ang = math.radians(90.0 + k * 72.0)
        pts.append((math.cos(ang) * star_r, math.sin(ang) * star_r))
    # Star drawing order: 0 -> 2 -> 4 -> 1 -> 3 -> 0
    star_edges = [
        (pts[0], pts[2]),
        (pts[2], pts[4]),
        (pts[4], pts[1]),
        (pts[1], pts[3]),
        (pts[3], pts[0]),
    ]

    ring_r = 0.66
    aa = 2.6 / res
    canvas = np.zeros((res, res, 4), dtype=np.float32)

    outline_col = np.array([0x22, 0x0A, 0x2A], dtype=np.float32) / 255.0

    if variant == "painting":
        # Unfinished/dashed crimson-purple sketch: solid partial ring + dashed guide arc + 3/5 star strokes
        d_solid_ring = _sd_arc_dash(ring_r, 125.0, 335.0)
        d_dashed_ring = _sd_arc_dash(ring_r, 342.0, 118.0, dash_count=5, duty=0.50)

        d_solid_star = np.minimum(
            np.minimum(_sd_segment(*star_edges[0][0], *star_edges[0][1]), _sd_segment(*star_edges[1][0], *star_edges[1][1])),
            _sd_segment(*star_edges[2][0], *star_edges[2][1]),
        )
        # 4th edge drawn ~56% with brush tip dot
        e3a, e3b = star_edges[3]
        e3_mid = (e3a[0] + (e3b[0] - e3a[0]) * 0.56, e3a[1] + (e3b[1] - e3a[1]) * 0.56)
        d_solid_star = np.minimum(d_solid_star, _sd_segment(e3a[0], e3a[1], e3_mid[0], e3_mid[1]))

        # Remaining guide segments (dashed)
        def _dashed_seg(ax: float, ay: float, bx: float, by: float, count: int = 3) -> np.ndarray:
            best = np.full_like(r, 999.0)
            for i in range(count):
                t0 = i / count
                t1 = t0 + 0.52 / count
                best = np.minimum(
                    best,
                    _sd_segment(ax + (bx - ax) * t0, ay + (by - ay) * t0, ax + (bx - ax) * t1, ay + (by - ay) * t1),
                )
            return best

        d_dashed_star = np.minimum(
            _dashed_seg(e3_mid[0], e3_mid[1], e3b[0], e3b[1], count=2),
            _dashed_seg(*star_edges[4][0], *star_edges[4][1], count=3),
        )

        # Subtle dark purple outline for dashed guides
        guide_stroke = 0.036
        guide_outline = 0.072
        guide_col = np.array([0x7C, 0x1B, 0x54], dtype=np.float32) / 255.0
        d_guide = np.minimum(d_dashed_ring, d_dashed_star)
        canvas = _alpha_over(canvas, np.broadcast_to(outline_col, (res, res, 3)).copy(), (1.0 - _smoothstep(guide_outline - aa, guide_outline + aa, d_guide)) * 0.65)
        canvas = _alpha_over(canvas, np.broadcast_to(guide_col, (res, res, 3)).copy(), (1.0 - _smoothstep(guide_stroke - aa, guide_stroke + aa, d_guide)) * 0.72)

        # Firm drawn strokes (dark purple-crimson ink with crisp outline)
        stroke_w = 0.054
        outline_w = 0.098
        d_solid = np.minimum(d_solid_ring, d_solid_star)
        ink_col = np.array([0xA8, 0x22, 0x62], dtype=np.float32) / 255.0
        ink_hi = np.array([0xD4, 0x4A, 0x8C], dtype=np.float32) / 255.0
        canvas = _alpha_over(canvas, np.broadcast_to(outline_col, (res, res, 3)).copy(), (1.0 - _smoothstep(outline_w - aa, outline_w + aa, d_solid)) * 0.90)
        canvas = _alpha_over(canvas, np.broadcast_to(ink_col, (res, res, 3)).copy(), (1.0 - _smoothstep(stroke_w - aa, stroke_w + aa, d_solid)) * 0.92)
        canvas = _alpha_over(canvas, np.broadcast_to(ink_hi, (res, res, 3)).copy(), (1.0 - _smoothstep(stroke_w * 0.36 - aa, stroke_w * 0.36 + aa, d_solid)) * 0.50)

        # Active brush tip glow at end of edge 3
        d_tip_halo = _sd_circle(px, py, e3_mid[0], e3_mid[1], 0.115)
        d_tip = _sd_circle(px, py, e3_mid[0], e3_mid[1], 0.068)
        canvas = _alpha_over(canvas, np.broadcast_to(np.array([0xFF, 0x4E, 0xA8], dtype=np.float32) / 255.0, (res, res, 3)).copy(), np.exp(-np.maximum(d_tip_halo, 0.0) / 0.06) * 0.45)
        canvas = _alpha_over(canvas, np.broadcast_to(outline_col, (res, res, 3)).copy(), (1.0 - _smoothstep(0.036 - aa, 0.036 + aa, d_tip)) * 0.95)
        canvas = _alpha_over(canvas, np.broadcast_to(np.array([0xFF, 0x7A, 0xBE], dtype=np.float32) / 255.0, (res, res, 3)).copy(), (1.0 - _smoothstep(-aa, aa, d_tip)) * 0.98)
    else:
        # Completed glowing demonic crimson-purple sigil
        d_ring = np.abs(r - ring_r)
        d_inner_ring = np.abs(r - 0.28)
        d_star = np.full_like(r, 999.0)
        for p0, p1 in star_edges:
            d_star = np.minimum(d_star, _sd_segment(p0[0], p0[1], p1[0], p1[1]))

        # Cardinal diamond accents around the outer ring (well inside [-1, 1] canvas)
        d_pips = np.full_like(r, 999.0)
        for ang_deg in (0.0, 90.0, 180.0, 270.0):
            rad = math.radians(ang_deg)
            cx_p, cy_p = math.cos(rad) * 0.77, math.sin(rad) * 0.77
            rx_p, ry_p = _rot(px, py, cx_p, cy_p, 45.0)
            d_pips = np.minimum(d_pips, _sd_round_box(rx_p, ry_p, cx_p, cy_p, 0.052, 0.052, 0.01))

        # Central diamond core
        rx_c, ry_c = _rot(px, py, 0.0, 0.0, 45.0)
        d_center = _sd_round_box(rx_c, ry_c, 0.0, 0.0, 0.115, 0.115, 0.018)

        d_main = np.minimum(np.minimum(d_ring, d_star), np.minimum(d_inner_ring + 0.012, d_pips))

        # Soft crimson-magenta outer glow halo
        glow_col = np.array([0xFF, 0x2A, 0x8A], dtype=np.float32) / 255.0
        glow_a = np.exp(-np.maximum(d_main, 0.0) / 0.085) * 0.44
        glow_center = np.exp(-np.maximum(d_center, 0.0) / 0.13) * 0.48
        canvas = _alpha_over(canvas, np.broadcast_to(glow_col, (res, res, 3)).copy(), np.clip(glow_a + glow_center, 0.0, 0.62))

        # Crisp dark purple-black outline for guaranteed contrast on White / Gold / Diamond
        outline_w = 0.108
        body_w = 0.060
        core_w = 0.024
        d_all_solid = np.minimum(d_main, d_center - 0.008)
        canvas = _alpha_over(canvas, np.broadcast_to(outline_col, (res, res, 3)).copy(), 1.0 - _smoothstep(outline_w - aa, outline_w + aa, d_all_solid))

        # Rich gradient body (#C8166E bottom -> #FF45A8 top)
        t_vert = np.clip((0.75 - py) / 1.5, 0.0, 1.0)
        c_bot = np.array([0xC8, 0x16, 0x6E], dtype=np.float32) / 255.0
        c_top = np.array([0xFF, 0x45, 0xA8], dtype=np.float32) / 255.0
        body_rgb = np.zeros((res, res, 3), dtype=np.float32)
        for c in range(3):
            body_rgb[:, :, c] = c_bot[c] * (1.0 - t_vert) + c_top[c] * t_vert
        canvas = _alpha_over(canvas, body_rgb, 1.0 - _smoothstep(body_w - aa, body_w + aa, d_all_solid))

        # Bright luminous pink-white core inside strokes and center jewel
        core_col = np.array([0xFF, 0xE0, 0xF4], dtype=np.float32) / 255.0
        canvas = _alpha_over(canvas, np.broadcast_to(core_col, (res, res, 3)).copy(), (1.0 - _smoothstep(core_w - aa, core_w + aa, d_main)) * 0.92)
        rx_ci, ry_ci = _rot(px, py, 0.0, 0.0, 45.0)
        d_ci = _sd_round_box(rx_ci, ry_ci, 0.0, 0.0, 0.062, 0.062, 0.01)
        canvas = _alpha_over(canvas, np.broadcast_to(np.array([0xFF, 0xF4, 0xFC], dtype=np.float32) / 255.0, (res, res, 3)).copy(), (1.0 - _smoothstep(-aa, aa, d_ci)) * 0.98)

    img_hi = Image.fromarray(np.round(np.clip(canvas, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGBA")
    return base.trim_and_fit(img_hi, target_size=size, margin_ratio=0.04)


def build_rune_preview(
    outputs: dict[str, Path],
    preview_path: Path,
    rune_x: float = 0.50,
    rune_y: float = 0.42,
    rune_size_px: float = 26.0,
) -> None:
    """Render standalone rune icons and a 2x3 overlay test on Normal/Gold/Diamond dolls."""
    sample_doll_path = OUT_DIR / "icon_doll_normal.png"
    if sample_doll_path.is_file():
        sw, sh = Image.open(sample_doll_path).size
        aspect = sh / max(1, sw)
    else:
        aspect = 1.0
    pad = 24
    solo_w, solo_h = 260, 290
    cell_w = 240 if aspect < 0.75 else 190
    cell_h = max(160, int(round((cell_w - 24) * aspect)) + 56) if aspect < 0.75 else 190
    left_w = solo_w
    right_w = cell_w * 3 + pad * 2
    canvas_w = pad * 3 + left_w + right_w
    canvas_h = pad * 2 + max(solo_h * 2 + pad, cell_h * 2 + pad + 90)
    canvas = Image.new("RGBA", (canvas_w, canvas_h), (24, 16, 38, 255))
    draw = ImageDraw.Draw(canvas)

    try:
        font_title = ImageFont.truetype("arialbd.ttf", 20)
        font_label = ImageFont.truetype("arialbd.ttf", 14)
    except OSError:
        font_title = ImageFont.load_default()
        font_label = font_title

    # Left column: standalone painting & painted runes
    for idx, spec in enumerate(RUNE_SPECS):
        x0 = pad
        y0 = pad + idx * (solo_h + pad)
        draw.rounded_rectangle(
            (x0, y0, x0 + solo_w, y0 + solo_h),
            radius=18,
            fill=(46, 31, 71, 255),
            outline=(138, 98, 210, 255),
            width=3,
        )
        draw.text((x0 + 18, y0 + 14), spec["title"], fill=(255, 255, 255, 255), font=font_title)
        icon = Image.open(outputs[spec["key"]]).convert("RGBA").resize((210, 210), Image.Resampling.LANCZOS)
        canvas.paste(icon, (x0 + (solo_w - 210) // 2, y0 + 56), icon)

    # Right matrix: overlay on Normal / Gold / Diamond dolls at chest position
    rx0 = pad * 2 + left_w
    ref_w = 112.0 if aspect < 0.75 else 88.0
    draw.text(
        (rx0, pad),
        f"CHEST OVERLAY PREVIEW (X={rune_x:.2f}, Y={rune_y:.2f}, SIZE={rune_size_px:.0f}/{ref_w:.0f})",
        fill=(255, 224, 96, 255),
        font=font_title,
    )
    doll_names = [("NORMAL", "icon_doll_normal.png"), ("GOLD", "icon_doll_gold.png"), ("DIAMOND", "icon_doll_diamond.png")]
    rune_keys = [("PAINTING", "icon_rune_painting"), ("PAINTED", "icon_rune_painted")]
    doll_w = cell_w - 24 if aspect < 0.75 else 160
    doll_h = max(1, int(round(doll_w * aspect)))
    rune_size = int(round(doll_w * (rune_size_px / ref_w)))

    for r_idx, (r_label, r_key) in enumerate(rune_keys):
        rune_img = Image.open(outputs[r_key]).convert("RGBA").resize((rune_size, rune_size), Image.Resampling.LANCZOS)
        for c_idx, (d_label, d_file) in enumerate(doll_names):
            cx = rx0 + c_idx * (cell_w + pad)
            cy = pad + 44 + r_idx * (cell_h + pad + 18)
            draw.rounded_rectangle(
                (cx, cy, cx + cell_w, cy + cell_h),
                radius=18,
                fill=(40, 28, 60, 255),
                outline=(108, 78, 170, 255),
                width=2,
            )
            doll_path = OUT_DIR / d_file
            if doll_path.is_file():
                doll_img = Image.open(doll_path).convert("RGBA").resize((doll_w, doll_h), Image.Resampling.LANCZOS)
                dx = cx + (cell_w - doll_w) // 2
                dy = cy + (cell_h - 22 - doll_h) // 2
                canvas.paste(doll_img, (dx, dy), doll_img)
                ox = dx + int(round(doll_w * rune_x)) - rune_size // 2
                oy = dy + int(round(doll_h * rune_y)) - rune_size // 2
                canvas.paste(rune_img, (ox, oy), rune_img)
            draw.text((cx + 12, cy + cell_h - 22), f"{d_label} · {r_label}", fill=(220, 210, 240, 255), font=font_label)

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(preview_path, format="PNG")
    print(f"[PREVIEW] Saved -> {preview_path}")


def generate_rune_icons(preview_path: Path) -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}
    for spec, variant in zip(RUNE_SPECS, ("painting", "painted")):
        key = spec["key"]
        final_img = _draw_rune_overlay(variant=variant, size=512, supersample=4)
        out_path = OUT_DIR / f"{key}.png"
        final_img.save(out_path, format="PNG")
        outputs[key] = out_path
        print(f"[GEN] {key} -> {out_path} ({final_img.size})")

    build_rune_preview(outputs, preview_path)
    return outputs


def generate_procedural_icons(preview_path: Path) -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}
    for spec, variant in zip(SPECS, ("normal", "gold", "diamond")):
        key = spec["key"]
        final_img = _draw_plush_doll(variant=variant, size=512, supersample=4)
        out_path = OUT_DIR / f"{key}.png"
        final_img.save(out_path, format="PNG")
        outputs[key] = out_path
        print(f"[GEN] {key} -> {out_path} ({final_img.size})")

    build_preview(outputs, preview_path)
    return outputs


def add_crisp_outline(
    img: Image.Image,
    thickness_px: float = 3.5,
    color: tuple[int, int, int] = (30, 22, 43),
) -> Image.Image:
    """Composite a smooth anti-aliased dark outline underneath an RGBA foreground."""
    if thickness_px <= 0.0:
        return img.convert("RGBA")
    rgba = np.array(img.convert("RGBA"), dtype=np.float32) / 255.0
    h, w, _ = rgba.shape
    src_a = rgba[:, :, 3]

    # Soft circular dilation using Euclidean radial falloff for smooth anti-aliased stroke
    pad = int(math.ceil(thickness_px)) + 1
    out_a = np.zeros((h, w), dtype=np.float32)
    padded = np.pad(src_a, ((pad, pad), (pad, pad)), mode="constant", constant_values=0.0)
    aa_width = 1.0
    for dy in range(-pad, pad + 1):
        for dx in range(-pad, pad + 1):
            dist = math.hypot(dx, dy)
            if dist > thickness_px + aa_width:
                continue
            weight = 1.0 if dist <= thickness_px - 0.5 * aa_width else max(
                0.0, min(1.0, (thickness_px + 0.5 * aa_width - dist) / aa_width)
            )
            if weight <= 0.0:
                continue
            shifted = padded[pad + dy : pad + dy + h, pad + dx : pad + dx + w]
            candidate = shifted * weight
            np.maximum(out_a, candidate, out=out_a)

    # Boost crispness slightly while preserving smooth antialiasing
    outline_rgb = np.array(color, dtype=np.float32) / 255.0
    canvas = np.zeros((h, w, 4), dtype=np.float32)
    canvas = _alpha_over(canvas, np.broadcast_to(outline_rgb, (h, w, 3)), out_a)
    canvas = _alpha_over(canvas, rgba[:, :, :3], src_a)
    return Image.fromarray(np.round(np.clip(canvas, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGBA")


def cut_icons(
    src_map: dict[str, Path],
    preview_path: Path,
    outline_px: float = 3.5,
    rune_preview_path: Path | None = None,
    rune_x: float = 0.50,
    rune_y: float = 0.42,
    rune_size_px: float = 26.0,
    canvas_width: int = 512,
    canvas_height: int = 512,
) -> dict[str, Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    outputs: dict[str, Path] = {}
    for spec in SPECS:
        key = spec["key"]
        src_path = src_map[key]
        if not src_path.is_file():
            raise SystemExit(f"Missing raw image for {key}: {src_path}")
        raw = Image.open(src_path)
        clean = base.remove_magenta_backdrop(raw)
        # Keep slightly extra room when outlining so the dark border never clips
        if canvas_width == canvas_height:
            fitted = base.trim_and_fit(clean, target_size=canvas_width, margin_ratio=0.07)
        else:
            fitted = trim_and_fit_rect(clean, target_w=canvas_width, target_h=canvas_height, margin_ratio=0.06)
        final_img = add_crisp_outline(fitted, thickness_px=outline_px)
        out_path = OUT_DIR / f"{key}.png"
        final_img.save(out_path, format="PNG")
        outputs[key] = out_path
        print(f"[CUT] {key} -> {out_path} ({final_img.size}, outline={outline_px}px)")

    build_preview(outputs, preview_path)
    if rune_preview_path is not None:
        rune_outputs = {spec["key"]: OUT_DIR / f"{spec['key']}.png" for spec in RUNE_SPECS}
        if all(p.is_file() for p in rune_outputs.values()):
            build_rune_preview(rune_outputs, rune_preview_path, rune_x=rune_x, rune_y=rune_y, rune_size_px=rune_size_px)
    return outputs


def upload_icons(outputs: dict[str, Path], api_key_env: str, specs: list[dict[str, str]] | None = None) -> None:
    api_key = base.resolve_api_key(api_key_env)
    headers = {"x-api-key": api_key}
    manifest = json.loads(UPLOAD_MANIFEST.read_text("utf-8")) if UPLOAD_MANIFEST.is_file() else {}
    target_specs = specs if specs is not None else SPECS

    for spec in target_specs:
        key = spec["key"]
        png_path = outputs[key]
        digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
        entry = manifest.get(key)
        if isinstance(entry, dict) and entry.get("sha256") == digest and entry.get("imageAssetId"):
            print(f"[SKIP] {key} unchanged -> rbxassetid://{entry['imageAssetId']}")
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

        result = (
            entry["result"]
            if (isinstance(entry, dict) and entry.get("sha256") == digest and isinstance(entry.get("result"), dict))
            else base.poll_operation(headers, entry["operation"])
        )
        decal_id = str(result.get("response", {}).get("assetId") or result.get("path", "").split("/")[-1])
        assert decal_id.isdigit(), f"Missing decalId in {result}"
        image_id = base.resolve_image_id_from_decal(headers, decal_id, result)
        entry["decalAssetId"] = decal_id
        entry["imageAssetId"] = image_id
        entry["result"] = result
        manifest[key] = entry
        UPLOAD_MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        if image_id:
            print(f"[OK] {key}: Decal={decal_id}, Image=rbxassetid://{image_id}")
        else:
            raise SystemExit(f"[ERR] {key}: Decal={decal_id}, could not resolve Image ID")

    print(f"[DONE] Saved manifest -> {UPLOAD_MANIFEST}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--procedural", action="store_true", help="Generate cute chibi doll icons procedurally with 4x SDF supersampling")
    parser.add_argument("--runes", action="store_true", help="Generate painting/painted demonic chest rune overlays")
    parser.add_argument("--normal", type=Path)
    parser.add_argument("--gold", type=Path)
    parser.add_argument("--diamond", type=Path)
    parser.add_argument("--preview-path", type=Path, required=True)
    parser.add_argument("--rune-preview-path", type=Path)
    parser.add_argument("--outline-px", type=float, default=3.5)
    parser.add_argument("--canvas-width", type=int, default=512)
    parser.add_argument("--canvas-height", type=int, default=512)
    parser.add_argument("--rune-x", type=float, default=0.50)
    parser.add_argument("--rune-y", type=float, default=0.42)
    parser.add_argument("--rune-size", type=float, default=26.0)
    parser.add_argument("--upload", action="store_true")
    parser.add_argument("--api-key-env", default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    if args.runes:
        outputs = generate_rune_icons(args.preview_path)
        if args.upload:
            upload_icons(outputs, args.api_key_env, specs=RUNE_SPECS)
        return

    if args.procedural:
        outputs = generate_procedural_icons(args.preview_path)
    else:
        if not args.normal or not args.gold or not args.diamond:
            raise SystemExit("Provide --normal, --gold, and --diamond, or pass --procedural")
        src_map = {
            "icon_doll_normal": args.normal,
            "icon_doll_gold": args.gold,
            "icon_doll_diamond": args.diamond,
        }
        outputs = cut_icons(
            src_map,
            args.preview_path,
            outline_px=args.outline_px,
            rune_preview_path=args.rune_preview_path,
            rune_x=args.rune_x,
            rune_y=args.rune_y,
            rune_size_px=args.rune_size,
            canvas_width=args.canvas_width,
            canvas_height=args.canvas_height,
        )

    if args.upload:
        upload_icons(outputs, args.api_key_env)


if __name__ == "__main__":
    main()
