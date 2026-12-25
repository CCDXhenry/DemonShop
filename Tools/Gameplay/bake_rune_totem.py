"""Offline rune totem template exporter, generator, UV baker, and Open Cloud uploader."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import math
import os
import re
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageDraw
import requests
from scipy.ndimage import binary_dilation, distance_transform_edt, gaussian_filter

ROOT = Path(__file__).resolve().parents[2]
BODY_DATA_PATH = ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Shared/BodySurfaceData.luau"
TOTEM_DIR = ROOT / "Assets/Totems"
MANIFEST_PATH = TOTEM_DIR / "totem_manifest.json"
MASK_DATA_LUAU_PATH = ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Shared/RuneTotemMaskData.luau"

UV_SIZE = 1024
GRID_SIZE = 96
CORE_THRESHOLD = 32
FRONT_NORMAL_MIN_Z_BAKE = 0.10
FRONT_NORMAL_MIN_Z_GRID = 0.24
EXCLUDED_TOTEM_PARTS = {"LeftHand", "RightHand", "LeftFoot", "RightFoot"}
CHEST_ANCHOR = (0.0, 0.05)
GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"


def parse_body_surface_data(path: Path) -> Dict[str, dict]:
    text = path.read_text(encoding="utf-8")
    parts: Dict[str, dict] = {}
    part_pattern = re.compile(r'parts\["([^"]+)"\]\s*=\s*\{(.*?)\n\}', re.S)
    vec3_pattern = re.compile(r"Vector3\.new\(([^,]+),\s*([^,]+),\s*([^)]+)\)")
    vec2_pattern = re.compile(r"Vector2\.new\(([^,]+),\s*([^)]+)\)")
    tri_pattern = re.compile(r"\{(\d+),\s*(\d+),\s*(\d+)\}")

    for match in part_pattern.finditer(text):
        name = match.group(1)
        body = match.group(2)

        size_m = re.search(r"size\s*=\s*Vector3\.new\(([^)]+)\)", body)
        tile_m = re.search(r"tile\s*=\s*Vector2\.new\(([^)]+)\)", body)
        rest_m = re.search(r"restOffset\s*=\s*Vector3\.new\(([^)]+)\)", body)
        assert size_m and tile_m and rest_m, f"Missing header fields for part {name}"

        size = tuple(float(x) for x in size_m.group(1).split(","))
        tile = tuple(float(x) for x in tile_m.group(1).split(","))
        rest = tuple(float(x) for x in rest_m.group(1).split(","))

        verts_block = re.search(r"vertices\s*=\s*\{(.*?)\n\t\},", body, re.S).group(1)
        uvs_block = re.search(r"uvs\s*=\s*\{(.*?)\n\t\},", body, re.S).group(1)
        tris_block = re.search(r"triangles\s*=\s*\{(.*?)\n\t\},", body, re.S).group(1)

        vertices = [(float(a), float(b), float(c)) for a, b, c in vec3_pattern.findall(verts_block)]
        uvs = [(float(u), float(v)) for u, v in vec2_pattern.findall(uvs_block)]
        triangles = [(int(a) - 1, int(b) - 1, int(c) - 1) for a, b, c in tri_pattern.findall(tris_block)]

        parts[name] = {
            "name": name,
            "size": np.array(size, dtype=np.float64),
            "tile": tile,
            "restOffset": np.array(rest, dtype=np.float64),
            "vertices": np.array(vertices, dtype=np.float64),
            "uvs": np.array(uvs, dtype=np.float64),
            "triangles": np.array(triangles, dtype=np.int32),
        }
    return parts


def compute_projection_bounds(parts: Dict[str, dict]) -> dict:
    min_x, max_x = math.inf, -math.inf
    min_y, max_y = math.inf, -math.inf
    front_tris: List[dict] = []

    for name, part in parts.items():
        size = part["size"]
        rest = part["restOffset"]
        verts = part["vertices"] * size + rest
        uvs = part["uvs"]
        for tri in part["triangles"]:
            i0, i1, i2 = int(tri[0]), int(tri[1]), int(tri[2])
            a, b, c = verts[i0], verts[i1], verts[i2]
            cross = np.cross(b - a, c - a)
            norm_len = float(np.linalg.norm(cross))
            if norm_len <= 1e-9:
                continue
            normal = cross / norm_len
            if normal[2] < FRONT_NORMAL_MIN_Z_BAKE:
                continue
            for p in (a, b, c):
                min_x = min(min_x, float(p[0]))
                max_x = max(max_x, float(p[0]))
                min_y = min(min_y, float(p[1]))
                max_y = max(max_y, float(p[1]))
            front_tris.append({
                "part": name,
                "a": a,
                "b": b,
                "c": c,
                "nz": float(normal[2]),
                "uva": uvs[i0],
                "uvb": uvs[i1],
                "uvc": uvs[i2],
            })

    cx = (min_x + max_x) * 0.5
    cy = (min_y + max_y) * 0.5
    span = max(max_x - min_x, max_y - min_y) * 1.06
    half = span * 0.5
    proj_min_x, proj_max_x = cx - half, cx + half
    proj_min_y, proj_max_y = cy - half, cy + half

    max_radius = 0.0
    for t in front_tris:
        for p in (t["a"], t["b"], t["c"]):
            d = math.hypot(float(p[0]) - CHEST_ANCHOR[0], float(p[1]) - CHEST_ANCHOR[1])
            if d > max_radius:
                max_radius = d

    return {
        "minX": proj_min_x,
        "maxX": proj_max_x,
        "minY": proj_min_y,
        "maxY": proj_max_y,
        "chestX": CHEST_ANCHOR[0],
        "chestY": CHEST_ANCHOR[1],
        "maxRadius": max_radius,
        "frontTris": front_tris,
    }


def rest_to_px(rx: float, ry: float, bounds: dict, size: int) -> Tuple[float, float]:
    u = (rx - bounds["minX"]) / (bounds["maxX"] - bounds["minX"])
    v = (bounds["maxY"] - ry) / (bounds["maxY"] - bounds["minY"])
    return u * size, v * size


def px_to_rest(px_x: np.ndarray, px_y: np.ndarray, bounds: dict, size: int) -> Tuple[np.ndarray, np.ndarray]:
    u = (px_x + 0.5) / size
    v = (px_y + 0.5) / size
    rx = bounds["minX"] + u * (bounds["maxX"] - bounds["minX"])
    ry = bounds["maxY"] - v * (bounds["maxY"] - bounds["minY"])
    return rx, ry


def rasterize_front_masks(bounds: dict, size: int, min_nz: float, exclude_parts: set[str] | None = None) -> Dict[str, np.ndarray]:
    part_masks: Dict[str, np.ndarray] = {}
    for tri in bounds["frontTris"]:
        if tri["nz"] < min_nz:
            continue
        pname = tri["part"]
        if exclude_parts and pname in exclude_parts:
            continue
        if pname not in part_masks:
            part_masks[pname] = np.zeros((size, size), dtype=bool)
        ax, ay = rest_to_px(float(tri["a"][0]), float(tri["a"][1]), bounds, size)
        bx, by = rest_to_px(float(tri["b"][0]), float(tri["b"][1]), bounds, size)
        cx, cy = rest_to_px(float(tri["c"][0]), float(tri["c"][1]), bounds, size)

        x0 = max(0, int(math.floor(min(ax, bx, cx))))
        x1 = min(size - 1, int(math.ceil(max(ax, bx, cx))))
        y0 = max(0, int(math.floor(min(ay, by, cy))))
        y1 = min(size - 1, int(math.ceil(max(ay, by, cy))))
        if x0 > x1 or y0 > y1:
            continue

        abx, aby = bx - ax, by - ay
        acx, acy = cx - ax, cy - ay
        det = abx * acy - aby * acx
        if abs(det) < 1e-8:
            continue

        xs = np.arange(x0, x1 + 1, dtype=np.float64)[None, :] + 0.5 - ax
        ys = np.arange(y0, y1 + 1, dtype=np.float64)[:, None] + 0.5 - ay
        u = (xs * acy - ys * acx) / det
        v = (abx * ys - aby * xs) / det
        inside = (u >= -1e-4) & (v >= -1e-4) & (u + v <= 1.0002)
        part_masks[pname][y0 : y1 + 1, x0 : x1 + 1] |= inside
    return part_masks


def export_template(bounds: dict, out_path: Path) -> None:
    part_masks = rasterize_front_masks(bounds, UV_SIZE, FRONT_NORMAL_MIN_Z_BAKE)
    canvas = np.zeros((UV_SIZE, UV_SIZE, 4), dtype=np.uint8)
    canvas[:, :, :3] = 28
    canvas[:, :, 3] = 255

    palette = [
        (190, 200, 220),
        (170, 205, 215),
        (205, 190, 215),
        (185, 215, 195),
        (215, 195, 185),
    ]
    combined = np.zeros((UV_SIZE, UV_SIZE), dtype=bool)
    for idx, (pname, mask) in enumerate(sorted(part_masks.items())):
        combined |= mask
        color = palette[idx % len(palette)]
        border = mask ^ binary_dilation(mask, iterations=1)
        canvas[mask, 0] = color[0]
        canvas[mask, 1] = color[1]
        canvas[mask, 2] = color[2]
        canvas[border, 0] = 90
        canvas[border, 1] = 110
        canvas[border, 2] = 140

    img = Image.fromarray(canvas, mode="RGBA")
    draw = ImageDraw.Draw(img)
    cx, cy = rest_to_px(bounds["chestX"], bounds["chestY"], bounds, UV_SIZE)
    draw.line([(cx - 18, cy), (cx + 18, cy)], fill=(255, 90, 180, 255), width=2)
    draw.line([(cx, cy - 18), (cx, cy + 18)], fill=(255, 90, 180, 255), width=2)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path)
    print(f"Exported front silhouette template -> {out_path}")


def generate_default_totem(bounds: dict, out_path: Path) -> Tuple[Path, Path]:
    hi = 2048
    part_masks_hi = rasterize_front_masks(
        bounds,
        hi,
        FRONT_NORMAL_MIN_Z_GRID,
        exclude_parts={"Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot"},
    )

    core_accum = np.zeros((hi, hi), dtype=np.float64)
    fill_accum = np.zeros((hi, hi), dtype=np.float64)

    def P(rx: float, ry: float) -> Tuple[float, float]:
        return rest_to_px(rx, ry, bounds, hi)

    def part_safe_frame(pname: str, margin_px: int) -> Tuple[np.ndarray, float, float, float, float, np.ndarray, np.ndarray]:
        mask = part_masks_hi[pname]
        dist = distance_transform_edt(mask)
        safe = dist >= margin_px
        if not np.any(safe):
            safe = mask
        ys, xs = np.nonzero(safe)
        rx, ry = px_to_rest(xs.astype(np.float64), ys.astype(np.float64), bounds, hi)
        cx = float(np.mean(rx))
        cy = float(np.mean(ry))
        # Compute principal axis along limb (top-to-bottom direction -> local +Y points upward along limb)
        top_sel = ry >= np.percentile(ry, 70)
        bot_sel = ry <= np.percentile(ry, 30)
        if np.any(top_sel) and np.any(bot_sel):
            dx = float(np.mean(rx[top_sel]) - np.mean(rx[bot_sel]))
            dy = float(np.mean(ry[top_sel]) - np.mean(ry[bot_sel]))
            length = math.hypot(dx, dy)
            if length > 1e-4:
                uy = np.array([dx / length, dy / length], dtype=np.float64)
            else:
                uy = np.array([0.0, 1.0], dtype=np.float64)
        else:
            uy = np.array([0.0, 1.0], dtype=np.float64)
        ux = np.array([uy[1], -uy[0]], dtype=np.float64)
        span_x = float(np.max(rx) - np.min(rx))
        span_y = float(np.max(ry) - np.min(ry))
        return safe, cx, cy, span_x, span_y, ux, uy

    def paint_shape(
        safe_mask: np.ndarray,
        shapes: List[dict],
        grad_center: Tuple[float, float],
        grad_scale: float,
    ) -> None:
        nonlocal core_accum, fill_accum
        c_img = Image.new("L", (hi, hi), 0)
        f_img = Image.new("L", (hi, hi), 0)
        c_draw = ImageDraw.Draw(c_img)
        f_draw = ImageDraw.Draw(f_img)

        for shp in shapes:
            kind = shp["kind"]
            if kind == "poly":
                pts = [P(x, y) for x, y in shp["pts"]]
                if shp.get("fill", False) and len(pts) >= 3:
                    f_draw.polygon(pts, fill=int(shp.get("fill_val", 230)))
                if shp.get("core_fill", False) and len(pts) >= 3:
                    c_draw.polygon(pts, fill=255)
                if shp.get("stroke", True):
                    w = max(4, int(round(shp.get("width", 11.0) * 2)))
                    draw_pts = pts + ([pts[0]] if shp.get("closed", True) and len(pts) >= 3 else [])
                    c_draw.line(draw_pts, fill=255, width=w)
                    r = w * 0.46
                    for px, py in draw_pts:
                        c_draw.ellipse((px - r, py - r, px + r, py + r), fill=255)
            elif kind == "circle":
                cx, cy = P(shp["cx"], shp["cy"])
                rx_px = abs(P(shp["cx"] + shp["rx"], shp["cy"])[0] - cx)
                ry_px = abs(P(shp["cx"], shp["cy"] + shp["ry"])[1] - cy)
                box = (cx - rx_px, cy - ry_px, cx + rx_px, cy + ry_px)
                if shp.get("fill", False):
                    f_draw.ellipse(box, fill=int(shp.get("fill_val", 230)))
                if shp.get("stroke", True):
                    w = max(4, int(round(shp.get("width", 10.0) * 2)))
                    c_draw.ellipse(box, outline=255, width=w)

        c_arr = np.array(c_img, dtype=np.float64)
        f_arr = np.array(f_img, dtype=np.float64)

        # Apply subtle radial/center energy gradient to fill for dimensional magic glow
        if np.any(f_arr > 0):
            ys, xs = np.nonzero(safe_mask & (f_arr > 0))
            if len(xs):
                rx, ry = px_to_rest(xs.astype(np.float64), ys.astype(np.float64), bounds, hi)
                d = np.hypot(rx - grad_center[0], ry - grad_center[1]) / max(grad_scale, 1e-4)
                # Center slightly brighter/hotter fading gently toward outer edge while staying clearly filled
                mod = np.clip(1.0 - 0.28 * np.clip(d, 0.0, 1.0), 0.72, 1.0)
                f_arr[ys, xs] *= mod

        c_arr[~safe_mask] = 0.0
        f_arr[~safe_mask] = 0.0
        core_accum = np.maximum(core_accum, c_arr)
        fill_accum = np.maximum(fill_accum, f_arr)

    def local_pts(cx: float, cy: float, ux: np.ndarray, uy: np.ndarray, pts: List[Tuple[float, float]]) -> List[Tuple[float, float]]:
        return [
            (cx + lx * float(ux[0]) + ly * float(uy[0]), cy + lx * float(ux[1]) + ly * float(uy[1]))
            for lx, ly in pts
        ]

    # 1. UpperTorso: Independent Demon Eye Main Emblem (strictly inside safe chest bounds)
    if "UpperTorso" in part_masks_hi:
        safe, cx, cy, _, _, _, _ = part_safe_frame("UpperTorso", 20)
        eye_y = 0.04
        ts = np.linspace(-1.0, 1.0, 29)
        upper_lid = [(float(0.56 * t), eye_y + float(0.28 * (1.0 - t * t))) for t in ts]
        lower_lid = [(float(0.56 * t), eye_y - float(0.28 * (1.0 - t * t))) for t in reversed(ts)]
        eye_poly = upper_lid + lower_lid[1:-1]

        torso_shapes: List[dict] = [
            # Filled almond eye + glowing rim
            {"kind": "poly", "pts": eye_poly, "fill": True, "fill_val": 215, "closed": True, "width": 12.0},
            # Inner iris ring (brighter fill core + crisp core outline)
            {"kind": "circle", "cx": 0.0, "cy": eye_y, "rx": 0.20, "ry": 0.20, "fill": True, "fill_val": 255, "width": 9.5},
            # Blazing vertical slit pupil
            {"kind": "poly", "pts": [(0.0, eye_y + 0.17), (0.062, eye_y), (0.0, eye_y - 0.17), (-0.062, eye_y)], "core_fill": True, "stroke": False},
            # Crown third-eye diamond above eye
            {"kind": "poly", "pts": [(0.0, 0.56), (0.11, 0.45), (0.0, 0.34), (-0.11, 0.45)], "fill": True, "fill_val": 240, "closed": True, "width": 9.5},
            # Lower inverted ritual chevron shield below eye (above waist seam)
            {"kind": "poly", "pts": [(-0.42, -0.32), (0.0, -0.42), (0.42, -0.32), (0.0, -0.60)], "fill": True, "fill_val": 225, "closed": True, "width": 10.0},
        ]
        # Symmetrical brow shards & pectoral flank runes
        for sign in (1.0, -1.0):
            torso_shapes.append({
                "kind": "poly",
                "pts": [(sign * 0.20, 0.36), (sign * 0.48, 0.48), (sign * 0.34, 0.28)],
                "fill": True,
                "fill_val": 220,
                "closed": True,
                "width": 8.5,
            })
            torso_shapes.append({
                "kind": "poly",
                "pts": [(sign * 0.62, 0.22), (sign * 0.71, 0.02), (sign * 0.62, -0.18), (sign * 0.54, 0.02)],
                "fill": True,
                "fill_val": 215,
                "closed": True,
                "width": 8.5,
            })
        paint_shape(safe, torso_shapes, (0.0, eye_y), 0.68)

    # 2. LowerTorso: Independent Waist Seal (wide belt emblem, strictly inside LowerTorso)
    if "LowerTorso" in part_masks_hi:
        safe, cx, cy, _, _, _, _ = part_safe_frame("LowerTorso", 16)
        waist_shapes: List[dict] = [
            {"kind": "poly", "pts": [(0.0, cy + 0.11), (0.19, cy), (0.0, cy - 0.11), (-0.19, cy)], "fill": True, "fill_val": 245, "closed": True, "width": 9.5},
            {"kind": "poly", "pts": [(0.0, cy + 0.052), (0.068, cy), (0.0, cy - 0.052), (-0.068, cy)], "core_fill": True, "stroke": False},
        ]
        for sign in (1.0, -1.0):
            waist_shapes.append({
                "kind": "poly",
                "pts": [(sign * 0.24, cy + 0.07), (sign * 0.62, cy + 0.03), (sign * 0.48, cy - 0.08), (sign * 0.26, cy - 0.05)],
                "fill": True,
                "fill_val": 220,
                "closed": True,
                "width": 8.5,
            })
        paint_shape(safe, waist_shapes, (0.0, cy), 0.58)

    # 3. UpperArms: Independent Heraldic Arm Seal aligned to limb axis
    for pname in ("LeftUpperArm", "RightUpperArm"):
        if pname not in part_masks_hi:
            continue
        safe, cx, cy, _, _, ux, uy = part_safe_frame(pname, 18)
        arm_shapes = [
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(0.0, 0.24), (0.11, 0.02), (0.0, -0.22), (-0.11, 0.02)]), "fill": True, "fill_val": 235, "closed": True, "width": 9.0},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(0.0, 0.11), (0.042, 0.02), (0.0, -0.09), (-0.042, 0.02)]), "core_fill": True, "stroke": False},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(-0.08, 0.27), (0.0, 0.34), (0.08, 0.27), (0.0, 0.29)]), "fill": True, "fill_val": 215, "closed": True, "width": 7.5},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(-0.07, -0.25), (0.0, -0.32), (0.07, -0.25), (0.0, -0.27)]), "fill": True, "fill_val": 215, "closed": True, "width": 7.5},
        ]
        paint_shape(safe, arm_shapes, (cx, cy), 0.34)

    # 4. LowerArms: Independent Bracer Seal aligned to forearm axis
    for pname in ("LeftLowerArm", "RightLowerArm"):
        if pname not in part_masks_hi:
            continue
        safe, cx, cy, _, _, ux, uy = part_safe_frame(pname, 18)
        forearm_shapes = [
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(0.0, 0.15), (0.10, 0.01), (0.0, -0.14), (-0.10, 0.01)]), "fill": True, "fill_val": 235, "closed": True, "width": 8.5},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(-0.10, -0.17), (0.10, -0.17)]), "closed": False, "width": 8.0},
        ]
        paint_shape(safe, forearm_shapes, (cx, cy), 0.22)

    # 5. UpperLegs: Independent Thigh Spearhead Seal
    for pname in ("LeftUpperLeg", "RightUpperLeg"):
        if pname not in part_masks_hi:
            continue
        safe, cx, cy, _, _, ux, uy = part_safe_frame(pname, 18)
        thigh_shapes = [
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(0.0, 0.22), (0.14, 0.04), (0.0, -0.24), (-0.14, 0.04)]), "fill": True, "fill_val": 235, "closed": True, "width": 9.5},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(0.0, 0.10), (0.048, 0.02), (0.0, -0.10), (-0.048, 0.02)]), "core_fill": True, "stroke": False},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(-0.15, 0.21), (0.0, 0.30), (0.15, 0.21), (0.0, 0.25)]), "fill": True, "fill_val": 220, "closed": True, "width": 8.0},
        ]
        paint_shape(safe, thigh_shapes, (cx, cy), 0.32)

    # 6. LowerLegs: Independent Shin Greave Seal
    for pname in ("LeftLowerLeg", "RightLowerLeg"):
        if pname not in part_masks_hi:
            continue
        safe, cx, cy, _, _, ux, uy = part_safe_frame(pname, 18)
        shin_shapes = [
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(-0.12, 0.18), (0.12, 0.18), (0.09, -0.02), (0.0, -0.21), (-0.09, -0.02)]), "fill": True, "fill_val": 235, "closed": True, "width": 9.0},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(0.0, 0.09), (0.042, 0.01), (0.0, -0.08), (-0.042, 0.01)]), "core_fill": True, "stroke": False},
            {"kind": "poly", "pts": local_pts(cx, cy, ux, uy, [(-0.11, -0.24), (0.11, -0.24)]), "closed": False, "width": 8.0},
        ]
        paint_shape(safe, shin_shapes, (cx, cy), 0.28)

    # Downsample both core and fill layers cleanly to UV_SIZE
    core_down = Image.fromarray(np.clip(np.round(core_accum), 0, 255).astype(np.uint8), mode="L").resize((UV_SIZE, UV_SIZE), Image.Resampling.LANCZOS)
    fill_down = Image.fromarray(np.clip(np.round(fill_accum), 0, 255).astype(np.uint8), mode="L").resize((UV_SIZE, UV_SIZE), Image.Resampling.LANCZOS)
    core_arr = np.array(core_down, dtype=np.uint8)
    fill_arr = np.array(fill_down, dtype=np.uint8)

    body_masks = rasterize_front_masks(
        bounds,
        UV_SIZE,
        FRONT_NORMAL_MIN_Z_GRID,
        exclude_parts={"Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot"},
    )
    allowed = np.zeros((UV_SIZE, UV_SIZE), dtype=bool)
    for m in body_masks.values():
        allowed |= m

    core_arr[~allowed] = 0
    fill_arr[~allowed] = 0
    core_arr[core_arr < 8] = 0
    fill_arr[fill_arr < 8] = 0

    out_core = np.zeros((UV_SIZE, UV_SIZE, 4), dtype=np.uint8)
    out_core[:, :, :3] = 255
    out_core[:, :, 3] = core_arr

    out_fill = np.zeros((UV_SIZE, UV_SIZE, 4), dtype=np.uint8)
    out_fill[:, :, :3] = 255
    out_fill[:, :, 3] = fill_arr

    out_path.parent.mkdir(parents=True, exist_ok=True)
    fill_path = out_path.with_name(f"{out_path.stem}_Fill{out_path.suffix}")
    Image.fromarray(out_core, mode="RGBA").save(out_path)
    Image.fromarray(out_fill, mode="RGBA").save(fill_path)
    print(f"Generated default totem artwork -> {out_path} & {fill_path}")
    return out_path, fill_path


def bake_totem(totem_path: Path, totem_id: str, bounds: dict, replace_masks: bool = False) -> Tuple[Path, Path]:
    img = Image.open(totem_path).convert("RGBA")
    if img.size != (UV_SIZE, UV_SIZE):
        img = img.resize((UV_SIZE, UV_SIZE), Image.Resampling.LANCZOS)
    rgba = np.array(img, dtype=np.float64)

    rgb_2d = rgba[:, :, :3].copy()
    alpha_2d = rgba[:, :, 3].copy()
    alpha_2d[alpha_2d < 4.0] = 0.0

    # Clip 2D channels to printable front body silhouette (including head, hands and feet)
    grid_masks_1024 = rasterize_front_masks(
        bounds,
        UV_SIZE,
        FRONT_NORMAL_MIN_Z_GRID,
        exclude_parts=None,
    )
    body_front_1024 = np.zeros((UV_SIZE, UV_SIZE), dtype=bool)
    for m in grid_masks_1024.values():
        body_front_1024 |= m
    alpha_2d[~body_front_1024] = 0.0

    # Premultiply RGB by normalized alpha before bilinear sampling to avoid dark halos on transparent edges
    a_norm_2d = alpha_2d / 255.0
    premul_rgb = rgb_2d * a_norm_2d[:, :, None]

    # Orthogonal bake onto 1024x1024 UV atlas across all front triangles
    # Channels: RGB = straight source totem color, A = totem line mask
    uv_rgba = np.zeros((UV_SIZE, UV_SIZE, 4), dtype=np.uint8)
    written = np.zeros((UV_SIZE, UV_SIZE), dtype=bool)
    min_x, max_x = bounds["minX"], bounds["maxX"]
    min_y, max_y = bounds["minY"], bounds["maxY"]

    def sample_bilinear(field: np.ndarray, fx: np.ndarray, fy: np.ndarray) -> np.ndarray:
        x0 = np.clip(np.floor(fx).astype(np.int32), 0, UV_SIZE - 1)
        y0 = np.clip(np.floor(fy).astype(np.int32), 0, UV_SIZE - 1)
        x1 = np.clip(x0 + 1, 0, UV_SIZE - 1)
        y1 = np.clip(y0 + 1, 0, UV_SIZE - 1)
        tx = np.clip(fx - x0, 0.0, 1.0)
        ty = np.clip(fy - y0, 0.0, 1.0)
        return (
            field[y0, x0] * (1.0 - tx) * (1.0 - ty)
            + field[y0, x1] * tx * (1.0 - ty)
            + field[y1, x0] * (1.0 - tx) * ty
            + field[y1, x1] * tx * ty
        )

    for tri in bounds["frontTris"]:
        uva, uvb, uvc = tri["uva"], tri["uvb"], tri["uvc"]
        ax, ay = float(uva[0]) * UV_SIZE, (1.0 - float(uva[1])) * UV_SIZE
        bx, by = float(uvb[0]) * UV_SIZE, (1.0 - float(uvb[1])) * UV_SIZE
        cx, cy = float(uvc[0]) * UV_SIZE, (1.0 - float(uvc[1])) * UV_SIZE
        abx, aby = bx - ax, by - ay
        acx, acy = cx - ax, cy - ay
        det = abx * acy - aby * acx
        if abs(det) < 1e-8:
            continue

        x0 = max(0, int(math.floor(min(ax, bx, cx))))
        x1 = min(UV_SIZE - 1, int(math.ceil(max(ax, bx, cx))))
        y0 = max(0, int(math.floor(min(ay, by, cy))))
        y1 = min(UV_SIZE - 1, int(math.ceil(max(ay, by, cy))))
        if x0 > x1 or y0 > y1:
            continue

        px_base = np.arange(x0, x1 + 1, dtype=np.float64)[None, :] - ax
        py_base = np.arange(y0, y1 + 1, dtype=np.float64)[:, None] - ay
        px_c = px_base + 0.5
        py_c = py_base + 0.5
        u_c = (px_c * acy - py_c * acx) / det
        v_c = (abx * py_c - aby * px_c) / det
        inside = (u_c >= -0.005) & (v_c >= -0.005) & (u_c + v_c <= 1.005)
        if not np.any(inside):
            continue

        px_in = px_base[0, :][np.where(inside)[1]]
        py_in = py_base[:, 0][np.where(inside)[0]]

        a3, b3, c3 = tri["a"], tri["b"], tri["c"]
        sub_offsets = (0.125, 0.375, 0.625, 0.875)
        acc_alpha = np.zeros(len(px_in), dtype=np.float64)
        acc_premul = np.zeros((len(px_in), 3), dtype=np.float64)

        for oy in sub_offsets:
            spy = py_in + oy
            for ox in sub_offsets:
                spx = px_in + ox
                su = np.clip((spx * acy - spy * acx) / det, 0.0, 1.0)
                sv = np.clip((abx * spy - aby * spx) / det, 0.0, 1.0 - su)
                sw = np.clip(1.0 - su - sv, 0.0, 1.0)

                rx = sw * a3[0] + su * b3[0] + sv * c3[0]
                ry = sw * a3[1] + su * b3[1] + sv * c3[1]
                fx = (rx - min_x) / (max_x - min_x) * (UV_SIZE - 1)
                fy = (max_y - ry) / (max_y - min_y) * (UV_SIZE - 1)

                a_sub = sample_bilinear(alpha_2d, fx, fy)
                acc_alpha += a_sub
                for ch in range(3):
                    acc_premul[:, ch] += sample_bilinear(premul_rgb[:, :, ch], fx, fy)

        a_vals = acc_alpha / 16.0
        out_rgba = np.zeros((len(px_in), 4), dtype=np.uint8)
        vis = a_vals > 0.5
        if np.any(vis):
            a_norm_vis = a_vals[vis] / 255.0
            for ch in range(3):
                c_vals = np.clip((acc_premul[vis, ch] / 16.0) / a_norm_vis, 0.0, 255.0)
                out_rgba[vis, ch] = np.clip(np.round(c_vals), 0, 255).astype(np.uint8)
            out_rgba[vis, 3] = np.clip(np.round(a_vals[vis]), 0, 255).astype(np.uint8)

        sub_rgba = uv_rgba[y0 : y1 + 1, x0 : x1 + 1]
        sub_w = written[y0 : y1 + 1, x0 : x1 + 1]
        sub_rgba[inside] = out_rgba
        sub_w[inside] = True

    # 2px UV edge dilate to eliminate mipmap / bilinear seam bleeding
    for _ in range(2):
        cur_w = written.copy()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            src_y0 = max(0, -dy)
            src_y1 = UV_SIZE - max(0, dy)
            src_x0 = max(0, -dx)
            src_x1 = UV_SIZE - max(0, dx)
            dst_y0 = max(0, dy)
            dst_y1 = UV_SIZE - max(0, -dy)
            dst_x0 = max(0, dx)
            dst_x1 = UV_SIZE - max(0, -dx)

            src_mask = cur_w[src_y0:src_y1, src_x0:src_x1]
            dst_mask = written[dst_y0:dst_y1, dst_x0:dst_x1]
            fill_mask = (~dst_mask) & src_mask
            if np.any(fill_mask):
                uv_rgba[dst_y0:dst_y1, dst_x0:dst_x1][fill_mask] = uv_rgba[src_y0:src_y1, src_x0:src_x1][fill_mask]
                written[dst_y0:dst_y1, dst_x0:dst_x1][fill_mask] = True

    uv_mask_path = TOTEM_DIR / f"{totem_id}_UVMask.png"
    Image.fromarray(uv_rgba, mode="RGBA").save(uv_mask_path)

    # Save visual preview (left = unactivated dark purple tint fill guide, right = activated source RGBA blend)
    template_path = TOTEM_DIR / "_BodyFrontTemplate.png"
    if not template_path.exists():
        export_template(bounds, template_path)
    template_img = Image.open(template_path).convert("RGBA")
    tmpl_arr = np.array(template_img, dtype=np.float64)

    guide_arr = tmpl_arr.copy()
    guide_alpha = a_norm_2d * 0.40
    for ch, val in enumerate((72.0, 46.0, 98.0)):
        guide_arr[:, :, ch] = guide_arr[:, :, ch] * (1.0 - guide_alpha) + val * guide_alpha

    lit_arr = tmpl_arr.copy()
    a_blend = a_norm_2d[:, :, None]
    lit_arr[:, :, :3] = lit_arr[:, :, :3] * (1.0 - a_blend) + rgb_2d * a_blend

    combined_preview = np.concatenate(
        [np.clip(guide_arr, 0, 255).astype(np.uint8), np.clip(lit_arr, 0, 255).astype(np.uint8)],
        axis=1,
    )
    preview_path = TOTEM_DIR / f"{totem_id}_Preview.png"
    Image.fromarray(combined_preview, mode="RGBA").save(preview_path)

    # Downsample source line Alpha to 96x96 1-bit authoritative grid
    alpha_96 = np.array(
        Image.fromarray(np.clip(np.round(alpha_2d), 0, 255).astype(np.uint8), mode="L").resize(
            (GRID_SIZE, GRID_SIZE), Image.Resampling.BILINEAR
        ),
        dtype=np.uint8,
    )
    bits = (alpha_96 > CORE_THRESHOLD).astype(np.uint8)
    total_cells = int(bits.sum())
    packed = bytearray(GRID_SIZE * GRID_SIZE // 8)
    flat_bits = bits.reshape(-1)
    for idx, bit in enumerate(flat_bits):
        if bit:
            packed[idx // 8] |= 1 << (idx % 8)
    b64 = base64.b64encode(bytes(packed)).decode("ascii")

    # Assign every valid cell to a painted R15 part (including hands/feet first so they don't bleed into arms/legs),
    # then drop EXCLUDED_TOTEM_PARTS from partCells so hands/feet are not mandatory per-part blockers.
    part_masks_96 = rasterize_front_masks(
        bounds,
        GRID_SIZE,
        FRONT_NORMAL_MIN_Z_GRID,
        exclude_parts=None,
    )
    part_dists_96 = {
        pname: distance_transform_edt(~pmask) for pname, pmask in part_masks_96.items()
    }
    part_cells: Dict[str, List[int]] = {pname: [] for pname in sorted(part_masks_96.keys())}
    for gy in range(GRID_SIZE):
        for gx in range(GRID_SIZE):
            if bits[gy, gx]:
                idx = gy * GRID_SIZE + gx
                matched = None
                for pname, pmask in part_masks_96.items():
                    if pmask[gy, gx]:
                        matched = pname
                        break
                if matched is None and part_dists_96:
                    matched = min(part_dists_96.keys(), key=lambda p: float(part_dists_96[p][gy, gx]))
                if matched is not None and matched not in EXCLUDED_TOTEM_PARTS:
                    part_cells[matched].append(idx)

    total_cells = sum(len(cells) for pname, cells in part_cells.items() if pname not in EXCLUDED_TOTEM_PARTS)

    emit_mask_data_luau(
        totem_id=totem_id,
        bounds=bounds,
        total_cells=total_cells,
        b64=b64,
        part_cells=part_cells,
        out_path=MASK_DATA_LUAU_PATH,
        replace_masks=replace_masks,
    )
    print(f"Baked UV mask -> {uv_mask_path} (totalCells={total_cells}, preview={preview_path})")
    return uv_mask_path, preview_path


def emit_mask_data_luau(
    totem_id: str,
    bounds: dict,
    total_cells: int,
    b64: str,
    part_cells: Dict[str, List[int]],
    out_path: Path,
    replace_masks: bool = False,
) -> None:
    part_lines: List[str] = []
    for pname in sorted(part_cells.keys()):
        if pname in EXCLUDED_TOTEM_PARTS:
            continue
        cells = part_cells[pname]
        if not cells:
            continue
        joined = ", ".join(str(c) for c in cells)
        part_lines.append(f'\t\t\t{{ id = "{pname}", count = {len(cells)}, cells = {{ {joined} }} }},')
    part_block = "\n".join(part_lines)

    entries = {}
    existing_text = out_path.read_text(encoding="utf-8") if out_path.exists() else ""
    if existing_text and not replace_masks:
        table = existing_text.split("local MASKS:", 1)[1].split("\n}\n", 1)[0]
        entries.update(
            (match.group(1), match.group(0))
            for match in re.finditer(r'^\t\["([^"]+)"\] = \{.*?^\t\},', table, re.MULTILINE | re.DOTALL)
        )
    entries[totem_id] = f'''	["{totem_id}"] = {{
		id = "{totem_id}",
		gridSize = GRID_SIZE,
		minX = {bounds["minX"]:.6f},
		maxX = {bounds["maxX"]:.6f},
		minY = {bounds["minY"]:.6f},
		maxY = {bounds["maxY"]:.6f},
		chestX = {bounds["chestX"]:.6f},
		chestY = {bounds["chestY"]:.6f},
		maxRadius = {bounds["maxRadius"]:.6f},
		totalCells = {total_cells},
		bits = DecodeBase64("{b64}", EXPECTED_BYTES),
		partCells = {{
{part_block}
		}},
	}},'''
    mask_block = "\n".join(entries.values())

    if existing_text and "local MASKS:" in existing_text:
        masks_pattern = re.compile(
            r"(local MASKS:\s*\{\s*\[string\]:\s*TotemMask\s*\}\s*=\s*\{\n)(.*?)(\n\}\n)",
            re.DOTALL,
        )
        new_content, count = masks_pattern.subn(
            lambda m: f"{m.group(1)}{mask_block}{m.group(3)}",
            existing_text,
            count=1,
        )
        if count == 1:
            out_path.write_text(new_content, encoding="utf-8")
            print(f"Updated Luau mask data in-place -> {out_path}")
            return

    content = f'''-- 预制符文图腾服务端 96×96 权威校验位图与纯规则查表模块（由 bake_rune_totem.py 离线生成）
--!strict
local GameConfig = require(script.Parent.GameConfig)

export type PartCells = {{
	id: string,
	count: number,
	cells: {{ number }},
}}

export type TotemMask = {{
	id: string,
	gridSize: number,
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	chestX: number,
	chestY: number,
	maxRadius: number,
	totalCells: number,
	bits: buffer,
	partCells: {{ PartCells }},
}}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DECODE_MAP: {{ [number]: number }} = {{}}
for i = 1, #ALPHABET do
	DECODE_MAP[string.byte(ALPHABET, i)] = i - 1
end

local function DecodeBase64(text: string, expectedBytes: number): buffer
	local out = buffer.create(expectedBytes)
	local write = 0
	local length = #text
	local i = 1
	while i <= length and write < expectedBytes do
		local c1 = DECODE_MAP[string.byte(text, i)] or 0
		local c2 = DECODE_MAP[string.byte(text, i + 1)] or 0
		local b3 = string.byte(text, i + 2)
		local b4 = string.byte(text, i + 3)
		local c3 = if b3 then DECODE_MAP[b3] else nil
		local c4 = if b4 then DECODE_MAP[b4] else nil
		local n = bit32.bor(bit32.lshift(c1, 18), bit32.lshift(c2, 12), bit32.lshift(c3 or 0, 6), c4 or 0)
		buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 16), 255))
		write += 1
		if c3 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 8), 255))
			write += 1
		end
		if c4 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(n, 255))
			write += 1
		end
		i += 4
	end
	return out
end

local GRID_SIZE = {GRID_SIZE}
local EXPECTED_BYTES = (GRID_SIZE * GRID_SIZE) // 8

local MASKS: {{ [string]: TotemMask }} = {{
{mask_block}
}}

local MaskData = {{}}

function MaskData.Get(id: string?): TotemMask
	if id and MASKS[id] then
		return MASKS[id]
	end
	return assert(MASKS[GameConfig.Paint.Rune.Totems.defaultId], "Default rune totem mask is not baked")
end

function MaskData.WorldToGrid(mask: TotemMask, x: number, y: number): (number?, number?)
	local spanX = mask.maxX - mask.minX
	local spanY = mask.maxY - mask.minY
	if spanX <= 1e-6 or spanY <= 1e-6 then
		return nil, nil
	end
	local u = (x - mask.minX) / spanX
	local v = (mask.maxY - y) / spanY
	if u < 0 or u >= 1 or v < 0 or v >= 1 then
		return nil, nil
	end
	local gx = math.clamp(math.floor(u * mask.gridSize), 0, mask.gridSize - 1)
	local gy = math.clamp(math.floor(v * mask.gridSize), 0, mask.gridSize - 1)
	return gx, gy
end

function MaskData.IsValidCell(mask: TotemMask, gx: number, gy: number): boolean
	if gx < 0 or gx >= mask.gridSize or gy < 0 or gy >= mask.gridSize then
		return false
	end
	local idx = gy * mask.gridSize + gx
	local byteVal = buffer.readu8(mask.bits, math.floor(idx / 8))
	return bit32.btest(byteVal, bit32.lshift(1, idx % 8))
end

local cellOwners: {{ [TotemMask]: {{ [number]: string }} }} = setmetatable({{}}, {{ __mode = "k" }}) :: any

local function Owners(mask: TotemMask): {{ [number]: string }}
	local existing = cellOwners[mask]
	if existing then return existing end
	local owners: {{ [number]: string }} = {{}}
	for _, entry in mask.partCells do
		for _, cell in entry.cells do owners[cell] = entry.id end
	end
	cellOwners[mask] = owners
	return owners
end

-- 将物理圆形笔头投到标准图集，按部位各轴比例分别换算检索范围和距离。
local function VisitBrushCells(mask: TotemMask, x: number, y: number, radius: number,
	covered: {{ [number]: boolean }}?, scale: Vector3?, partName: string?, stamp: boolean): number
	local spanX = mask.maxX - mask.minX
	local spanY = mask.maxY - mask.minY
	if spanX <= 1e-6 or spanY <= 1e-6 or radius <= 0 then return 0 end
	local sx, sy = if scale then scale.X else 1, if scale then scale.Y else 1
	local rx, ry = radius * sx, radius * sy
	local owners = if partName and #mask.partCells > 0 then Owners(mask) else nil
	local n = mask.gridSize
	local gxMin = math.max(0, math.floor(((x - rx - mask.minX) / spanX) * n))
	local gxMax = math.min(n - 1, math.floor(((x + rx - mask.minX) / spanX) * n))
	local gyMin = math.max(0, math.floor(((mask.maxY - (y + ry)) / spanY) * n))
	local gyMax = math.min(n - 1, math.floor(((mask.maxY - (y - ry)) / spanY) * n))
	local added = 0
	for gy = gyMin, gyMax do
		local dy = (mask.maxY - ((gy + 0.5) / n) * spanY - y) / sy
		for gx = gxMin, gxMax do
			local dx = (mask.minX + ((gx + 0.5) / n) * spanX - x) / sx
			local key = gy * n + gx
			-- 手脚等装饰像素不计入总目标，仅在未传 covered 的有效性探针（HasAnyValidCell）放行以显示笔迹；
			-- StampCircle 与 HasAnyUncoveredCell（传入 covered）严格按归属部位过滤，避免手脚永久触发画笔减速。
			if owners and owners[key] ~= partName and (stamp or covered ~= nil or owners[key] ~= nil) then continue end
			if dx * dx + dy * dy <= radius * radius and not (covered and covered[key]) and MaskData.IsValidCell(mask, gx, gy) then
				if not stamp or not covered then return 1 end
				covered[key] = true
				added += 1
			end
		end
	end
	return added
end

function MaskData.HasAnyValidCell(mask: TotemMask, x: number, y: number, radius: number, scale: Vector3?, partName: string?): boolean
	return VisitBrushCells(mask, x, y, radius, nil, scale, partName, false) > 0
end

function MaskData.HasAnyUncoveredCell(mask: TotemMask, x: number, y: number, radius: number, covered: {{ [number]: boolean }}?, scale: Vector3?, partName: string?): boolean
	return VisitBrushCells(mask, x, y, radius, covered, scale, partName, false) > 0
end

function MaskData.StampCircle(mask: TotemMask, x: number, y: number, radius: number, covered: {{ [number]: boolean }}, scale: Vector3?, partName: string?): number
	return VisitBrushCells(mask, x, y, radius, covered, scale, partName, true)
end

function MaskData.StampSegment(
	mask: TotemMask,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	radius: number,
	covered: {{ [number]: boolean }}
): number
	local dx = x1 - x0
	local dy = y1 - y0
	local dist = math.sqrt(dx * dx + dy * dy)
	local step = math.max(radius * 0.45, 0.02)
	local steps = math.max(1, math.ceil(dist / step))
	local total = 0
	for i = 0, steps do
		local alpha = i / steps
		total += MaskData.StampCircle(mask, x0 + dx * alpha, y0 + dy * alpha, radius, covered)
	end
	return total
end

function MaskData.ArePartsCovered(mask: TotemMask, covered: {{ [number]: boolean }}, minRatio: number): boolean
	local partCells = mask.partCells
	if not partCells or #partCells == 0 then
		return true
	end
	local ratio = math.clamp(minRatio, 0, 1)
	for _, entry in partCells do
		if entry.count > 0 then
			local required = math.max(1, math.ceil(entry.count * ratio))
			local hits = 0
			for _, idx in entry.cells do
				if covered[idx] then
					hits += 1
				end
			end
			if hits < required then
				return false
			end
		end
	end
	return true
end

function MaskData.ComputeProgress(
	coveredCount: number,
	totalCells: number,
	threshold: number,
	mask: TotemMask?,
	covered: {{ [number]: boolean }}?,
	partMinRatio: number
): number
	local ratio = math.clamp(threshold, 0, 1)
	local target = math.max(1, math.ceil(totalCells * ratio))
	local progress = math.min(1, coveredCount / target)
	if progress >= 1 and mask and covered and not MaskData.ArePartsCovered(mask, covered, partMinRatio) then
		return 0.99
	end
	return progress
end

return MaskData
'''
    out_path.write_text(content, encoding="utf-8")
    print(f"Generated Luau mask data -> {out_path}")


def upload_uv_mask(uv_mask_path: Path, totem_id: str, api_key_env: str = "SIXCUBE_ROBLOX_OPENCLOUD_KEY") -> str:
    api_key = os.environ.get(api_key_env) or os.environ.get("SIXCUBE_ROBLOX_OPENCLOUD_KEY") or os.environ.get("ROBLOX_API_KEY")
    if not api_key:
        raise RuntimeError(f"Missing {api_key_env} / SIXCUBE_ROBLOX_OPENCLOUD_KEY / ROBLOX_API_KEY")

    digest = hashlib.sha256(uv_mask_path.read_bytes()).hexdigest()
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8")) if MANIFEST_PATH.exists() else {}
    entry = manifest.get(totem_id, {})
    if entry.get("sha256") == digest and entry.get("imageAssetId"):
        print(f"Reusing uploaded asset for {totem_id}: rbxassetid://{entry['imageAssetId']}")
        return f"rbxassetid://{entry['imageAssetId']}"

    headers = {"x-api-key": api_key}
    payload = {
        "assetType": "Decal",
        "displayName": f"DemonShop_Totem_{totem_id}",
        "description": "Baked UV RGBA color rune totem texture (RGB=color, A=mask)",
        "creationContext": {"creator": {"groupId": GROUP_ID}},
    }
    with uv_mask_path.open("rb") as f:
        resp = requests.post(
            f"{API_BASE}/assets/v1/assets",
            headers=headers,
            files={
                "request": (None, json.dumps(payload), "application/json"),
                "fileContent": (uv_mask_path.name, f, "image/png"),
            },
            timeout=60,
        )
    if resp.status_code not in (200, 201, 202):
        raise RuntimeError(f"Open Cloud upload failed HTTP {resp.status_code}: {resp.text[:1000]}")

    op_path = resp.json()["path"].lstrip("/")
    if op_path.startswith("operations/"):
        op_path = "assets/v1/" + op_path

    import time
    result = None
    for _ in range(30):
        poll = requests.get(f"{API_BASE}/{op_path}", headers=headers, timeout=30)
        poll.raise_for_status()
        data = poll.json()
        if data.get("done"):
            if data.get("error"):
                raise RuntimeError(f"Open Cloud operation error: {data['error']}")
            result = data.get("response", {})
            break
        time.sleep(2)
    if not result:
        raise RuntimeError("Open Cloud upload polling timed out")

    decal_id = str(result.get("assetId") or result.get("path", "").split("/")[-1])
    # Resolve underlying Image assetId from Decal via Open Cloud asset delivery API
    image_id = decal_id
    try:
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
                        image_id = m.group(1).decode("ascii")
    except Exception:
        pass

    manifest[totem_id] = {
        "sha256": digest,
        "decalAssetId": decal_id,
        "imageAssetId": image_id,
        "uri": f"rbxassetid://{image_id}",
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Uploaded {totem_id}: Decal={decal_id}, Image=rbxassetid://{image_id}")
    return f"rbxassetid://{image_id}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--all", action="store_true", help="Export template, generate default, and bake")
    parser.add_argument("--export-template", action="store_true")
    parser.add_argument("--generate-default", action="store_true")
    parser.add_argument("--bake", type=str, default="")
    parser.add_argument("--id", type=str, default="DemonEye_01")
    parser.add_argument("--replace-masks", action="store_true", help="Clear existing MASKS entries before writing")
    parser.add_argument("--upload", action="store_true")
    parser.add_argument("--api-key-env", type=str, default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    parts = parse_body_surface_data(BODY_DATA_PATH)
    bounds = compute_projection_bounds(parts)

    if args.all or args.export_template:
        export_template(bounds, TOTEM_DIR / "_BodyFrontTemplate.png")
    if args.all or args.generate_default:
        generate_default_totem(bounds, TOTEM_DIR / "DemonEye_01.png")

    bake_target = Path(args.bake) if args.bake else (TOTEM_DIR / f"{args.id}.png" if args.all else None)
    if bake_target:
        if not bake_target.is_absolute():
            bake_target = ROOT / bake_target
        uv_path, _ = bake_totem(bake_target, args.id, bounds, replace_masks=args.replace_masks)
        if args.upload:
            upload_uv_mask(uv_path, args.id, args.api_key_env)
    elif args.upload:
        uv_path = TOTEM_DIR / f"{args.id}_UVMask.png"
        upload_uv_mask(uv_path, args.id, args.api_key_env)


if __name__ == "__main__":
    main()
