"""Generate 7 supersampled (4x) cartoon street-wandering expressions for WhiteR15 and a 2x4 preview sheet."""
from __future__ import annotations

import math
from pathlib import Path
from typing import Callable, Iterable, Sequence, Tuple

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FACES_DIR = ROOT / "Assets" / "Models" / "WhiteBody" / "Faces"
PREVIEW_PATH = Path(
    r"C:\Users\herong\.gemini\antigravity\brain\597f0910-43f4-42c6-ba7f-727500b7c3d7\scratch\street_faces_preview.png"
)

# 4x supersampling canvas (2048x2048 -> 512x512 via LANCZOS)
SCALE = 4
BASE_SIZE = 512
HI_SIZE = BASE_SIZE * SCALE

# Palette aligned with Face_Normal.png / Face_Stunned.png / Face_Hit.png
INK = (12, 12, 14, 255)
WHITE = (255, 255, 255, 255)
MOUTH_RED = (135, 12, 18, 255)
TONGUE_PINK = (255, 118, 165, 255)
BLUSH_PINK = (255, 148, 182, 155)
TEAR_BLUE = (46, 196, 255, 255)
SLEEPY_SHADOW = (115, 122, 138, 180)
TRANSPARENT = (0, 0, 0, 0)

# Base stroke width in 512px coordinates (~9px in Face_Normal.png)
STROKE_512 = 9.5

Point = Tuple[float, float]


def s(val: float) -> float:
    return val * SCALE


def sp(pt: Point) -> Point:
    return (pt[0] * SCALE, pt[1] * SCALE)


def cubic_bezier(p0: Point, p1: Point, p2: Point, p3: Point, steps: int = 80) -> list[Point]:
    pts: list[Point] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = (mt**3) * p0[0] + 3 * (mt**2) * t * p1[0] + 3 * mt * (t**2) * p2[0] + (t**3) * p3[0]
        y = (mt**3) * p0[1] + 3 * (mt**2) * t * p1[1] + 3 * mt * (t**2) * p2[1] + (t**3) * p3[1]
        pts.append((x, y))
    return pts


def quad_bezier(p0: Point, p1: Point, p2: Point, steps: int = 64) -> list[Point]:
    pts: list[Point] = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = (mt**2) * p0[0] + 2 * mt * t * p1[0] + (t**2) * p2[0]
        y = (mt**2) * p0[1] + 2 * mt * t * p1[1] + (t**2) * p2[1]
        pts.append((x, y))
    return pts


def draw_variable_stroke(
    draw: ImageDraw.ImageDraw,
    pts_512: Sequence[Point],
    width_fn: Callable[[float], float],
    color: Tuple[int, int, int, int] = INK,
) -> None:
    """Draw a smooth anti-aliased stroke with round caps/joins in 4x canvas space."""
    if len(pts_512) < 2:
        return
    # Resample densely by arc length
    pts = [sp(p) for p in pts_512]
    seg_lens: list[float] = [0.0]
    total = 0.0
    for i in range(1, len(pts)):
        d = math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1])
        total += d
        seg_lens.append(total)
    if total < 1e-3:
        r = s(width_fn(0.5)) * 0.5
        x, y = pts[0]
        draw.ellipse((x - r, y - r, x + r, y + r), fill=color)
        return

    samples = max(int(total / 2.0), 40)
    idx = 0
    for k in range(samples + 1):
        target = total * (k / samples)
        while idx < len(seg_lens) - 2 and seg_lens[idx + 1] < target:
            idx += 1
        d0 = seg_lens[idx]
        d1 = seg_lens[idx + 1]
        frac = 0.0 if d1 <= d0 else (target - d0) / (d1 - d0)
        x = pts[idx][0] + (pts[idx + 1][0] - pts[idx][0]) * frac
        y = pts[idx][1] + (pts[idx + 1][1] - pts[idx][1]) * frac
        t = k / samples
        r = s(width_fn(t)) * 0.5
        draw.ellipse((x - r, y - r, x + r, y + r), fill=color)


def draw_stroke(
    draw: ImageDraw.ImageDraw,
    pts_512: Sequence[Point],
    width_512: float = STROKE_512,
    color: Tuple[int, int, int, int] = INK,
    taper: bool = False,
) -> None:
    if taper:
        def fn(t: float) -> float:
            # Gentle tapered ends like Face_Normal eyebrows
            return width_512 * (0.45 + 0.55 * math.sin(math.pi * t) ** 0.55)
    else:
        def fn(t: float) -> float:
            return width_512

    draw_variable_stroke(draw, pts_512, fn, color=color)


def ellipse_pts(cx: float, cy: float, rx: float, ry: float, start_deg: float, end_deg: float, steps: int = 72) -> list[Point]:
    pts: list[Point] = []
    for i in range(steps + 1):
        deg = start_deg + (end_deg - start_deg) * (i / steps)
        rad = math.radians(deg)
        pts.append((cx + rx * math.cos(rad), cy + ry * math.sin(rad)))
    return pts


def draw_clipped_eye(
    base_img: Image.Image,
    cx: float,
    cy: float,
    rx: float,
    ry: float,
    top_cut_y: float,
    top_tilt: float,
    bot_cut_y: float | None = None,
    pupil_offset: Point = (0.0, 0.0),
    pupil_r: float = 20.0,
    highlight_r: float = 6.5,
    extra_highlight: bool = False,
    draw_top_lid: bool = True,
    draw_bottom_lid: bool = False,
) -> None:
    """Draw a clean half-lidded or full cartoon eye with white sclera clipped inside the open lid."""
    # Create eye shape mask in 4x coordinates
    eye_layer = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    mask = Image.new("L", (HI_SIZE, HI_SIZE), 0)
    mdraw = ImageDraw.Draw(mask)

    # Full ellipse mask
    mdraw.ellipse(
        (s(cx - rx), s(cy - ry), s(cx + rx), s(cy + ry)),
        fill=255,
    )

    # Cut away above top eyelid line: y = top_cut_y + top_tilt * (x - cx)
    if top_cut_y > cy - ry - 5:
        poly_top = [
            sp((cx - rx - 30, cy - ry - 50)),
            sp((cx + rx + 30, cy - ry - 50)),
            sp((cx + rx + 30, top_cut_y + top_tilt * (rx + 30))),
            sp((cx - rx - 30, top_cut_y + top_tilt * (-rx - 30))),
        ]
        mdraw.polygon(poly_top, fill=0)

    # Cut away below bottom eyelid line if requested
    if bot_cut_y is not None and bot_cut_y < cy + ry + 5:
        poly_bot = [
            sp((cx - rx - 30, bot_cut_y)),
            sp((cx + rx + 30, bot_cut_y)),
            sp((cx + rx + 30, cy + ry + 50)),
            sp((cx - rx - 30, cy + ry + 50)),
        ]
        mdraw.polygon(poly_bot, fill=0)

    # Fill sclera + pupil inside masked layer
    edraw = ImageDraw.Draw(eye_layer)
    edraw.rectangle((0, 0, HI_SIZE, HI_SIZE), fill=WHITE)
    px = cx + pupil_offset[0]
    py = cy + pupil_offset[1]
    edraw.ellipse(
        (s(px - pupil_r), s(py - pupil_r), s(px + pupil_r), s(py + pupil_r)),
        fill=INK,
    )
    # Main highlight
    hx = px - pupil_r * 0.34
    hy = py - pupil_r * 0.34
    edraw.ellipse(
        (s(hx - highlight_r), s(hy - highlight_r), s(hx + highlight_r), s(hy + highlight_r)),
        fill=WHITE,
    )
    if extra_highlight:
        hx2 = px + pupil_r * 0.36
        hy2 = py + pupil_r * 0.34
        r2 = highlight_r * 0.6
        edraw.ellipse(
            (s(hx2 - r2), s(hy2 - r2), s(hx2 + r2), s(hy2 + r2)),
            fill=WHITE,
        )

    # Apply mask to sclera+pupil
    r, g, b, _ = eye_layer.split()
    eye_layer = Image.merge("RGBA", (r, g, b, mask))
    base_img.alpha_composite(eye_layer)

    # Draw thick black outline around visible perimeter
    odraw = ImageDraw.Draw(base_img)
    # Sample full ellipse, filter points inside open region, connect smoothly
    pts = ellipse_pts(cx, cy, rx, ry, 0, 360, steps=180)
    visible_pts: list[Point] = []
    for x, y in pts:
        top_y = top_cut_y + top_tilt * (x - cx)
        ok_top = y >= top_y - 0.5
        ok_bot = True if bot_cut_y is None else (y <= bot_cut_y + 0.5)
        if ok_top and ok_bot:
            visible_pts.append((x, y))

    # Split into contiguous arcs in case wrap-around happens at angle 0
    if visible_pts:
        # Rotate list so wrap-around gap is at boundary
        arcs: list[list[Point]] = []
        cur: list[Point] = [visible_pts[0]]
        for p in visible_pts[1:]:
            if math.hypot(p[0] - cur[-1][0], p[1] - cur[-1][1]) > 15.0:
                arcs.append(cur)
                cur = [p]
            else:
                cur.append(p)
        arcs.append(cur)
        if len(arcs) > 1 and math.hypot(arcs[0][0][0] - arcs[-1][-1][0], arcs[0][0][1] - arcs[-1][-1][1]) <= 15.0:
            arcs[0] = arcs[-1] + arcs[0]
            arcs.pop()
        for arc in arcs:
            if len(arc) >= 2:
                draw_stroke(odraw, arc, STROKE_512)

    # Draw upper lid chord across the ellipse
    if draw_top_lid and top_cut_y > cy - ry - 2:
        lid_pts: list[Point] = []
        for x, y in pts:
            top_y = top_cut_y + top_tilt * (x - cx)
            if abs(y - top_y) < 3.0:
                pass
        # Solve intersection of y = top_cut_y + top_tilt*(x - cx) with ellipse
        # Use parametric search
        xs_in = []
        for i in range(400):
            x = (cx - rx - 2) + (2 * rx + 4) * (i / 399)
            y = top_cut_y + top_tilt * (x - cx)
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.001:
                xs_in.append((x, y))
        if len(xs_in) >= 2:
            # Extend slightly past corners for cute cartoon lid overhang
            p_start = xs_in[0]
            p_end = xs_in[-1]
            dx = p_end[0] - p_start[0]
            dy = p_end[1] - p_start[1]
            norm = max(math.hypot(dx, dy), 1e-4)
            ext = 5.0
            p0 = (p_start[0] - dx / norm * ext, p_start[1] - dy / norm * ext)
            p1 = (p_end[0] + dx / norm * ext, p_end[1] + dy / norm * ext)
            draw_stroke(odraw, [p0, p1], STROKE_512 + 1.0)


def draw_open_mouth_d(
    img: Image.Image,
    cx: float,
    cy: float,
    half_w: float,
    height: float,
    teeth_h: float = 16.0,
    tongue_w: float = 48.0,
    tongue_h: float = 28.0,
    skew_y: float = 0.0,
) -> None:
    """Draw a cartoon open laughing mouth matching Face_Normal style (dark red interior, white upper teeth, pink tongue)."""
    layer = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    mask = Image.new("L", (HI_SIZE, HI_SIZE), 0)

    top_pts = quad_bezier(
        (cx - half_w, cy - skew_y),
        (cx, cy + 16),
        (cx + half_w, cy + skew_y),
        steps=48,
    )
    bot_pts = cubic_bezier(
        (cx + half_w, cy + skew_y),
        (cx + half_w * 0.68, cy + height * 1.15),
        (cx - half_w * 0.68, cy + height * 1.15),
        (cx - half_w, cy - skew_y),
        steps=64,
    )
    outline_pts = top_pts + bot_pts[1:]
    poly_hi = [sp(p) for p in outline_pts]

    mdraw = ImageDraw.Draw(mask)
    mdraw.polygon(poly_hi, fill=255)

    ldraw = ImageDraw.Draw(layer)
    ldraw.rectangle((0, 0, HI_SIZE, HI_SIZE), fill=MOUTH_RED)
    # Upper white teeth band
    teeth_pts = [
        sp((cx - half_w - 10, cy - 20)),
        sp((cx + half_w + 10, cy - 20)),
        sp((cx + half_w + 10, cy + teeth_h + skew_y * 0.4)),
        sp((cx, cy + teeth_h + 7)),
        sp((cx - half_w - 10, cy + teeth_h - skew_y * 0.4)),
    ]
    ldraw.polygon(teeth_pts, fill=WHITE)

    # Pink tongue at bottom
    ty_center = cy + height * 0.84
    ldraw.ellipse(
        (
            s(cx - tongue_w),
            s(ty_center - tongue_h),
            s(cx + tongue_w),
            s(ty_center + tongue_h),
        ),
        fill=TONGUE_PINK,
    )

    r, g, b, _ = layer.split()
    layer = Image.merge("RGBA", (r, g, b, mask))
    img.alpha_composite(layer)

    draw = ImageDraw.Draw(img)
    draw_stroke(draw, outline_pts + [outline_pts[0]], STROKE_512)
    # Small smile corner ticks
    draw_stroke(draw, [(cx - half_w - 8, cy - skew_y - 6), (cx - half_w + 5, cy - skew_y + 5)], 6.5, taper=True)
    draw_stroke(draw, [(cx + half_w + 8, cy + skew_y - 6), (cx + half_w - 5, cy + skew_y + 5)], 6.5, taper=True)


def draw_blush(img: Image.Image, cx: float, cy: float, rx: float = 28.0, ry: float = 15.0) -> None:
    layer = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(layer)
    draw.ellipse((s(cx - rx), s(cy - ry), s(cx + rx), s(cy + ry)), fill=BLUSH_PINK)
    img.alpha_composite(layer)


# ---------------------------------------------------------------------------
# 7 New Street Expressions (coordinate reference: Face_Normal 512x512)
# Left eye center ~(167, 212), Right eye center ~(344, 212)
# Eyebrows y ~ 125..140, Mouth center ~(256, 338)
# ---------------------------------------------------------------------------

def build_smug() -> Image.Image:
    """得意坏笑：高低挑眉 + 半眯斜眼 + 歪嘴坏笑"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Left brow cocked high, right brow flat/low smug
    draw_stroke(draw, quad_bezier((112, 134), (165, 102), (218, 126)), 9.5, taper=True)
    draw_stroke(draw, quad_bezier((296, 146), (348, 142), (402, 148)), 9.5, taper=True)

    # Half-lidded smug eyes looking toward right
    draw_clipped_eye(
        img, cx=167, cy=214, rx=65, ry=65,
        top_cut_y=200, top_tilt=0.06,
        pupil_offset=(22, 8), pupil_r=20, highlight_r=6.5,
    )
    draw_clipped_eye(
        img, cx=345, cy=214, rx=65, ry=65,
        top_cut_y=200, top_tilt=-0.04,
        pupil_offset=(22, 8), pupil_r=20, highlight_r=6.5,
    )

    # Asymmetric cocky smirk with cheeky exposed corner grin on right
    layer = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    mask = Image.new("L", (HI_SIZE, HI_SIZE), 0)
    top_smirk = cubic_bezier((168, 344), (235, 354), (305, 344), (356, 306), steps=64)
    bot_smirk = cubic_bezier((356, 306), (336, 366), (242, 372), (168, 344), steps=64)
    # Actually keep left half closed line and open up nicely toward the right
    smirk_top = cubic_bezier((176, 344), (242, 354), (304, 340), (354, 304), steps=64)
    smirk_bot = cubic_bezier((354, 304), (336, 354), (268, 364), (176, 344), steps=64)
    poly = [sp(p) for p in (smirk_top + smirk_bot[1:])]
    ImageDraw.Draw(mask).polygon(poly, fill=255)
    ldraw = ImageDraw.Draw(layer)
    ldraw.rectangle((0, 0, HI_SIZE, HI_SIZE), fill=WHITE)
    # Little red shadow at very bottom-right inside grin
    ldraw.ellipse((s(270), s(336), s(352), s(370)), fill=MOUTH_RED)
    r, g, b, _ = layer.split()
    img.alpha_composite(Image.merge("RGBA", (r, g, b, mask)))

    draw_stroke(draw, smirk_top, 9.5)
    draw_stroke(draw, smirk_bot, 9.0)
    # Cheeky smirk dimple tick on right corner
    draw_stroke(draw, quad_bezier((346, 294), (360, 302), (362, 318)), 7.5, taper=True)
    return img


def build_sleepy() -> Image.Image:
    """犯困半睁眼：下垂眉 + 沉重上眼皮 + 眼袋 + 哈欠小嘴"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Droopy sleepy brows (/ \)
    draw_stroke(draw, quad_bezier((114, 152), (164, 134), (212, 128)), 9.0, taper=True)
    draw_stroke(draw, quad_bezier((300, 128), (348, 134), (398, 152)), 9.0, taper=True)

    # Heavy-lidded half-closed eyes, pupils resting low/half-covered
    draw_clipped_eye(
        img, cx=167, cy=214, rx=64, ry=60,
        top_cut_y=212, top_tilt=0.05,
        pupil_offset=(0, 14), pupil_r=20, highlight_r=6.0,
    )
    draw_clipped_eye(
        img, cx=345, cy=214, rx=64, ry=60,
        top_cut_y=212, top_tilt=-0.05,
        pupil_offset=(0, 14), pupil_r=20, highlight_r=6.0,
    )

    # Subtle tired under-eye lines
    draw_stroke(draw, quad_bezier((126, 286), (167, 298), (208, 286)), 6.0, color=SLEEPY_SHADOW, taper=True)
    draw_stroke(draw, quad_bezier((304, 286), (345, 298), (386, 286)), 6.0, color=SLEEPY_SHADOW, taper=True)

    # Small sleepy oval yawn mouth
    mx, my, mrx, mry = 256.0, 344.0, 35.0, 29.0
    layer = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    mask = Image.new("L", (HI_SIZE, HI_SIZE), 0)
    ImageDraw.Draw(mask).ellipse((s(mx - mrx), s(my - mry), s(mx + mrx), s(my + mry)), fill=255)
    ldraw = ImageDraw.Draw(layer)
    ldraw.rectangle((0, 0, HI_SIZE, HI_SIZE), fill=MOUTH_RED)
    ldraw.ellipse((s(mx - 24), s(my + 2), s(mx + 24), s(my + 34)), fill=TONGUE_PINK)
    r, g, b, _ = layer.split()
    img.alpha_composite(Image.merge("RGBA", (r, g, b, mask)))

    mouth_pts = ellipse_pts(mx, my, mrx, mry, 0, 360, steps=96)
    draw_stroke(draw, mouth_pts, 9.5)
    return img


def build_derpy() -> Image.Image:
    """呆萌斗鸡眼：高低眉 + 大小眼内斜视 + 波浪歪嘴吐舌"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Goofy mismatched eyebrows
    draw_stroke(draw, quad_bezier((112, 124), (164, 102), (214, 122)), 9.5, taper=True)
    draw_stroke(draw, quad_bezier((296, 138), (346, 126), (398, 146)), 9.5, taper=True)

    # Mismatched eye sizes with cross-eyed pupils
    draw_clipped_eye(
        img, cx=165, cy=212, rx=69, ry=69,
        top_cut_y=120, top_tilt=0.0,
        pupil_offset=(31, 6), pupil_r=21, highlight_r=7.0,
        draw_top_lid=False,
    )
    draw_clipped_eye(
        img, cx=346, cy=216, rx=58, ry=58,
        top_cut_y=120, top_tilt=0.0,
        pupil_offset=(-27, -4), pupil_r=19, highlight_r=6.5,
        draw_top_lid=False,
    )

    # Draw pink tongue hanging out on the right side first, then wavy mouth line over its root
    t_pts = cubic_bezier((266, 336), (272, 396), (336, 396), (334, 326), steps=64)
    t_poly = [sp(p) for p in ([(266, 334)] + t_pts + [(334, 324)])]
    draw.polygon(t_poly, fill=TONGUE_PINK)
    draw_stroke(draw, t_pts, 9.0)
    # Tongue center crease
    draw_stroke(draw, quad_bezier((300, 334), (303, 355), (303, 370)), 6.5, taper=True)

    # Goofy wavy tilted mouth line
    mouth_pts = cubic_bezier((162, 344), (210, 314), (278, 354), (348, 320), steps=80)
    draw_stroke(draw, mouth_pts, 9.5)
    # Small corner ticks
    draw_stroke(draw, [(154, 336), (165, 349)], 7.0, taper=True)
    draw_stroke(draw, [(344, 312), (354, 326)], 7.0, taper=True)
    return img


def build_side_eye() -> Image.Image:
    """斜眼怀疑：一高一低怀疑眉 + 窄缝斜视眼（向左看）+ 撇平短嘴"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Left brow flat and low, right brow arched up suspiciously
    draw_stroke(draw, quad_bezier((110, 154), (164, 148), (218, 152)), 9.5, taper=True)
    draw_stroke(draw, quad_bezier((296, 134), (348, 108), (400, 132)), 9.5, taper=True)

    # Narrow suspicious squint eyes, pupils glued to the left side
    draw_clipped_eye(
        img, cx=167, cy=214, rx=65, ry=52,
        top_cut_y=188, top_tilt=0.0,
        bot_cut_y=244,
        pupil_offset=(-32, 3), pupil_r=19, highlight_r=6.0,
    )
    draw_clipped_eye(
        img, cx=345, cy=214, rx=65, ry=52,
        top_cut_y=188, top_tilt=0.0,
        bot_cut_y=244,
        pupil_offset=(-32, 3), pupil_r=19, highlight_r=6.0,
    )
    # Crisp bottom eyelid lines for narrow squint
    draw_stroke(draw, [(108, 244), (226, 244)], 9.5)
    draw_stroke(draw, [(286, 244), (404, 244)], 9.5)

    # Skeptical flat slightly tilted mouth shifted mildly left
    mouth_pts = quad_bezier((180, 342), (248, 332), (318, 338), steps=64)
    draw_stroke(draw, mouth_pts, 10.0)
    # Tiny side downturn tick
    draw_stroke(draw, [(316, 334), (322, 344)], 7.0, taper=True)
    return img


def build_whistle() -> Image.Image:
    """吹口哨：轻松弯眉 + 笑眯弧眼 + 嘟起圆圈口哨嘴 + 音符"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Cheerful light eyebrows
    draw_stroke(draw, quad_bezier((116, 136), (166, 114), (212, 132)), 9.0, taper=True)
    draw_stroke(draw, quad_bezier((298, 128), (348, 110), (396, 132)), 9.0, taper=True)

    # Relaxed side-glancing whistling eyes (happy upturned curve lower + looking away playfully)
    # Wait: thick relaxed arc eyes (like carefree smiling arcs, thicker & gently curved)
    # Or cute upturned eyes looking away! Let's make them carefree curved arcs slightly different from Happy's sharp ^ ^:
    # Actually, looking playfully upward-left with big eyes + small "o" mouth + music note is SUPER expressive AND distinct from Happy!
    draw_clipped_eye(
        img, cx=167, cy=208, rx=64, ry=64,
        top_cut_y=115, top_tilt=0.0,
        pupil_offset=(-20, -18), pupil_r=19, highlight_r=6.5,
        draw_top_lid=False,
    )
    draw_clipped_eye(
        img, cx=345, cy=208, rx=64, ry=64,
        top_cut_y=115, top_tilt=0.0,
        pupil_offset=(-20, -18), pupil_r=19, highlight_r=6.5,
        draw_top_lid=False,
    )

    # Pursed little "o" whistle mouth slightly right-of-center
    mx, my, mrx, mry = 278.0, 338.0, 22.0, 23.0
    draw.ellipse((s(mx - mrx), s(my - mry), s(mx + mrx), s(my + mry)), fill=MOUTH_RED)
    draw_stroke(draw, ellipse_pts(mx, my, mrx, mry, 0, 360, steps=72), 9.5)

    # Bold eighth note floating at lower right (x ~ 358..396, y ~ 305..365)
    # Note head (tilted oval)
    nx, ny = 356.0, 356.0
    head_pts = []
    for i in range(48):
        ang = 2 * math.pi * i / 48
        lx = 16.0 * math.cos(ang)
        ly = 11.5 * math.sin(ang)
        rot = math.radians(-24)
        rx_p = lx * math.cos(rot) - ly * math.sin(rot)
        ry_p = lx * math.sin(rot) + ly * math.cos(rot)
        head_pts.append(sp((nx + rx_p, ny + ry_p)))
    draw.polygon(head_pts, fill=INK)
    # Stem + flag
    stem_top = (368.0, 294.0)
    draw_stroke(draw, [(368.0, 354.0), stem_top], 8.5)
    flag_pts = cubic_bezier(stem_top, (392.0, 306.0), (402.0, 322.0), (386.0, 338.0), steps=40)
    draw_stroke(draw, flag_pts, 8.5, taper=True)
    return img


def build_pout() -> Image.Image:
    """委屈撇嘴：八字委屈眉 + 水汪汪大眼 + 淡粉腮红 + 委屈撇嘴"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Puppy-dog / \ brows lifted cleanly above the eyes
    draw_stroke(draw, quad_bezier((110, 134), (163, 118), (212, 106)), 9.5, taper=True)
    draw_stroke(draw, quad_bezier((300, 106), (349, 118), (402, 134)), 9.5, taper=True)

    # Soft pink cheeks
    draw_blush(img, 126, 290, rx=28, ry=15)
    draw_blush(img, 386, 290, rx=28, ry=15)

    # Big watery eyes with large pupils and double sparkle highlights
    draw_clipped_eye(
        img, cx=167, cy=214, rx=66, ry=66,
        top_cut_y=115, top_tilt=0.0,
        pupil_offset=(2, 4), pupil_r=28, highlight_r=9.5,
        extra_highlight=True, draw_top_lid=False,
    )
    draw_clipped_eye(
        img, cx=345, cy=214, rx=66, ry=66,
        top_cut_y=115, top_tilt=0.0,
        pupil_offset=(-2, 4), pupil_r=28, highlight_r=9.5,
        extra_highlight=True, draw_top_lid=False,
    )

    # Tiny cute tear bead at right eye lower-outer corner
    tear_pts = cubic_bezier(
        (406, 264), (426, 286), (420, 310), (404, 310), steps=36
    ) + cubic_bezier(
        (404, 310), (388, 310), (386, 286), (406, 264), steps=36
    )
    draw.polygon([sp(p) for p in tear_pts], fill=TEAR_BLUE)
    draw_stroke(draw, tear_pts, 6.0)

    # Pouting upside-down U curve + cute lower lip push-up arc
    pout_pts = cubic_bezier((196, 350), (224, 318), (288, 318), (316, 350), steps=64)
    draw_stroke(draw, pout_pts, 9.5)
    draw_stroke(draw, quad_bezier((238, 366), (256, 359), (274, 366)), 6.5, taper=True)
    return img


def build_happy() -> Image.Image:
    """元气眯眼笑：高弯眉 + ^ ^ 眯眼笑 + 淡粉腮红 + 灿烂大笑嘴"""
    img = Image.new("RGBA", (HI_SIZE, HI_SIZE), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    # Cheerful high arched brows
    draw_stroke(draw, quad_bezier((112, 134), (165, 108), (214, 132)), 9.5, taper=True)
    draw_stroke(draw, quad_bezier((298, 132), (347, 108), (400, 134)), 9.5, taper=True)

    # Soft rosy blush
    draw_blush(img, 122, 270, rx=30, ry=16)
    draw_blush(img, 390, 270, rx=30, ry=16)

    # Bold ^ ^ happy squinting eye arcs
    def draw_happy_eye(cx: float, cy: float) -> None:
        pts = cubic_bezier(
            (cx - 56, cy + 20),
            (cx - 32, cy - 38),
            (cx + 32, cy - 38),
            (cx + 56, cy + 20),
            steps=64,
        )
        def wfn(t: float) -> float:
            return 10.0 + 4.5 * math.sin(math.pi * t)
        draw_variable_stroke(draw, pts, wfn)

    draw_happy_eye(167, 214)
    draw_happy_eye(345, 214)

    # Big energetic open laugh mouth
    draw_open_mouth_d(img, cx=256.0, cy=304.0, half_w=96.0, height=76.0, teeth_h=18.0, tongue_w=54.0, tongue_h=30.0)
    return img


SPECS: list[Tuple[str, str, Callable[[], Image.Image]]] = [
    ("Face_Smug.png", "得意坏笑", build_smug),
    ("Face_Sleepy.png", "犯困半睁眼", build_sleepy),
    ("Face_Derpy.png", "呆萌斗鸡眼", build_derpy),
    ("Face_SideEye.png", "斜眼怀疑", build_side_eye),
    ("Face_Whistle.png", "吹口哨", build_whistle),
    ("Face_Pout.png", "委屈撇嘴", build_pout),
    ("Face_Happy.png", "元气眯眼笑", build_happy),
]


def make_preview_grid(items: Sequence[Tuple[str, str, Path]]) -> None:
    cols, rows = 4, 2
    cell_w, cell_h = 340, 390
    pad = 24
    bg_w = cols * cell_w + (cols + 1) * pad
    bg_h = rows * cell_h + (rows + 1) * pad
    sheet = Image.new("RGBA", (bg_w, bg_h), (236, 239, 244, 255))
    draw = ImageDraw.Draw(sheet)

    try:
        font_title = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 20)
        font_sub = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 16)
    except OSError:
        font_title = ImageFont.load_default()
        font_sub = ImageFont.load_default()

    for idx, (fname, zh_label, img_path) in enumerate(items):
        r = idx // cols
        c = idx % cols
        x0 = pad + c * (cell_w + pad)
        y0 = pad + r * (cell_h + pad)
        # Card background simulating WhiteR15 white head surface
        draw.rounded_rectangle(
            (x0, y0, x0 + cell_w, y0 + cell_h),
            radius=18,
            fill=(255, 255, 255, 255),
            outline=(205, 212, 222, 255),
            width=2,
        )
        face = Image.open(img_path).convert("RGBA").resize((300, 300), Image.Resampling.LANCZOS)
        sheet.alpha_composite(face, (x0 + 20, y0 + 14))
        draw.text((x0 + cell_w // 2, y0 + 332), fname, fill=(28, 32, 38, 255), font=font_title, anchor="mm")
        draw.text((x0 + cell_w // 2, y0 + 362), zh_label, fill=(95, 105, 120, 255), font=font_sub, anchor="mm")

    PREVIEW_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW_PATH, "PNG")


def main() -> None:
    FACES_DIR.mkdir(parents=True, exist_ok=True)
    preview_items: list[Tuple[str, str, Path]] = [
        ("Face_Normal.png", "现有基准：开心大笑", FACES_DIR / "Face_Normal.png")
    ]
    for fname, zh_label, builder in SPECS:
        hi = builder()
        out = hi.resize((BASE_SIZE, BASE_SIZE), Image.Resampling.LANCZOS)
        out_path = FACES_DIR / fname
        out.save(out_path, "PNG")
        bbox = out.getbbox()
        print(f"Saved {fname}: size={out.size}, mode={out.mode}, bbox={bbox}")
        preview_items.append((fname, zh_label, out_path))

    make_preview_grid(preview_items)
    print(f"Preview saved: {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
