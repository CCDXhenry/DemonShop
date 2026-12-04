"""Generate high-detail crimson demon summoning sigil PNG, bake multi-rift spread topology, and upload via Open Cloud."""

from __future__ import annotations

import argparse
import base64
import hashlib
import heapq
import json
import math
import os
import re
import struct
import time
from collections import deque
from pathlib import Path
from typing import Iterable

import requests
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Horror"
SIGIL_PNG = OUT_DIR / "WallRitual_CrimsonSeal.png"
PREVIEW_PNG = OUT_DIR / "WallRitual_CrimsonSeal_Preview.png"
MANIFEST_PATH = OUT_DIR / "wall_ritual_manifest.json"
LUAU_OUT = ROOT / "Scripts/ReplicatedStorage/Scripts/Shared/WallRitualSigilData.luau"

GROUP_ID = "33977495"
API_BASE = "https://apis.roblox.com"
HI_RES = 2048
FINAL_RES = 1024
GRID_SIZE = 96
MICRO_GRID_SIZE = 64
NUM_SEEDS = 4
LAYERS_PER_SEED = 24
TOTAL_CELLS = NUM_SEEDS * LAYERS_PER_SEED  # 96
CENTER_X = 0.5
CENTER_Y = 0.50


def pt(r: float, angle: float, scale: float = HI_RES) -> tuple[float, float]:
    return (
        (CENTER_X + math.cos(angle) * r) * scale,
        (CENTER_Y + math.sin(angle) * r) * scale,
    )


def draw_polyline(
    draw: ImageDraw.ImageDraw,
    pts: list[tuple[float, float]],
    width: int,
    fill: int = 255,
) -> None:
    if len(pts) < 2:
        return
    draw.line(pts, fill=fill, width=width, joint="curve")
    r = max(1, width // 2)
    for x, y in pts:
        draw.ellipse((x - r, y - r, x + r, y + r), fill=fill)


def draw_ring(
    draw: ImageDraw.ImageDraw,
    radius: float,
    width: int,
    fill: int = 255,
    segments: int = 180,
) -> None:
    pts = [pt(radius, i * math.tau / segments) for i in range(segments + 1)]
    draw.line(pts, fill=fill, width=width, joint="curve")


def draw_jagged_rift(
    draw: ImageDraw.ImageDraw,
    start: tuple[float, float],
    end: tuple[float, float],
    width: int,
    seed_val: int,
    jag: float = 0.014,
) -> None:
    sx, sy = start
    ex, ey = end
    dx, dy = ex - sx, ey - sy
    length = math.hypot(dx, dy)
    if length < 1e-3:
        return
    nx, ny = -dy / length, dx / length
    steps = max(4, int(length / (HI_RES * 0.03)))
    pts = [(sx, sy)]
    for i in range(1, steps):
        t = i / steps
        wave = math.sin(t * math.pi * 3.0 + seed_val * 1.7) * 0.65 + math.cos(t * math.pi * 5.0 + seed_val * 2.9) * 0.35
        amp = jag * HI_RES * math.sin(t * math.pi)
        pts.append((sx + dx * t + nx * wave * amp, sy + dy * t + ny * wave * amp))
    pts.append((ex, ey))
    draw_polyline(draw, pts, width=width)


def build_sigil_images() -> tuple[Image.Image, Image.Image]:
    """Build 1024x1024 RGBA sigil texture and dark-wall preview image."""
    core_mask = Image.new("L", (HI_RES, HI_RES), 0)
    glow_mask = Image.new("L", (HI_RES, HI_RES), 0)
    d_core = ImageDraw.Draw(core_mask)
    d_glow = ImageDraw.Draw(glow_mask)

    w_heavy = round(HI_RES * 0.0195)
    w_med = round(HI_RES * 0.0122)
    w_thin = round(HI_RES * 0.0076)

    # 1. Outer double binding rings + sharp contract thorns + tick notches
    draw_ring(d_core, 0.432, w_heavy)
    draw_ring(d_core, 0.404, w_thin)
    draw_ring(d_core, 0.342, w_med)
    draw_ring(d_glow, 0.432, round(w_heavy * 1.85), fill=220)
    draw_ring(d_glow, 0.342, round(w_med * 1.8), fill=190)

    # 12 outer contract spikes & rune medallions
    for i in range(12):
        ang = -math.pi / 2 + i * math.tau / 12
        tip = pt(0.476, ang)
        left = pt(0.432, ang - 0.048)
        right = pt(0.432, ang + 0.048)
        draw_polyline(d_core, [left, tip, right], w_thin)
        draw_polyline(d_glow, [left, tip, right], w_thin * 2, fill=170)

        # Minor radial tick marks between spikes
        mid_ang = ang + math.tau / 24
        draw_polyline(d_core, [pt(0.410, mid_ang), pt(0.432, mid_ang)], w_thin)

    # 2. 12 intricate demonic glyphs in the outer band (radius 0.376)
    glyph_patterns = [
        [(0, -1.6, 0, 1.6), (-0.9, -0.7, 0, -1.6), (0, -1.6, 0.9, -0.7), (-0.8, 0.3, 0.8, -0.2)],
        [(-0.9, -1.5, 0.9, 0.0), (0.9, 0.0, -0.9, 1.5), (-0.9, 1.5, -0.9, -1.5), (0.0, -0.9, 0.9, -1.4)],
        [(-0.8, -0.8, 0, -1.6), (0, -1.6, 0.8, -0.8), (0, -1.6, 0, 1.6), (-0.9, 0.7, 0.9, 0.7)],
        [(-0.9, -1.5, -0.9, 1.5), (-0.9, 1.5, 0.9, 0.1), (0.9, 0.1, 0.9, -1.5), (-0.4, -0.3, 0.4, -0.9)],
        [(-0.9, -1.5, 0.9, 1.5), (0.9, -1.5, -0.9, 1.5), (-0.9, 0.0, 0.9, 0.0), (0, -1.6, 0, -0.8)],
        [(0, -1.6, 0, 1.6), (0, -0.8, -0.9, -1.5), (0, 0.0, 0.9, -0.8), (0, 0.8, -0.9, 0.1)],
    ]
    for i in range(12):
        ang = -math.pi / 2 + (i + 0.5) * math.tau / 12
        cx, cy = pt(0.376, ang)
        tx, ty = -math.sin(ang) * 0.0125 * HI_RES, math.cos(ang) * 0.0125 * HI_RES
        ix, iy = -math.cos(ang) * 0.0115 * HI_RES, -math.sin(ang) * 0.0115 * HI_RES
        for x0, y0, x1, y1 in glyph_patterns[i % len(glyph_patterns)]:
            p0 = (cx + tx * x0 + ix * y0, cy + ty * x0 + iy * y0)
            p1 = (cx + tx * x1 + ix * y1, cy + ty * x1 + iy * y1)
            draw_polyline(d_core, [p0, p1], w_thin)

    # 3. Interlocking hexagram / twin inverted triangles + barbed tips
    for tri in range(2):
        offset = tri * math.pi
        for edge in range(3):
            a0 = -math.pi / 2 + offset + edge * math.tau / 3
            a1 = a0 + math.tau / 3
            p0 = pt(0.340, a0)
            p1 = pt(0.340, a1)
            draw_polyline(d_core, [p0, p1], w_med)
            draw_polyline(d_glow, [p0, p1], round(w_med * 2.0), fill=165)

            # Barbed vertex sigil
            v_ang = a0
            draw_polyline(d_core, [pt(0.340, v_ang - 0.055), pt(0.365, v_ang), pt(0.340, v_ang + 0.055)], w_thin)

    # 4. Inner hexagram / diamond lattice + energy ring
    draw_ring(d_core, 0.214, w_med)
    draw_ring(d_glow, 0.214, round(w_med * 1.9), fill=160)
    for i in range(6):
        ang = -math.pi / 2 + i * math.tau / 6
        p_out = pt(0.340, ang)
        p_mid = pt(0.214, ang)
        draw_jagged_rift(d_core, p_out, p_mid, w_thin, i + 10, jag=0.008)
        # Small node circles on inner ring
        nx, ny = p_mid
        nr = HI_RES * 0.012
        d_core.ellipse((nx - nr, ny - nr, nx + nr, ny + nr), outline=255, width=w_thin)

    # 5. Organic branching corruption rifts from 4 main perimeter fracture nodes inward
    seed_angles = [-math.pi / 2, math.pi / 6, 5 * math.pi / 6, math.pi / 2]
    for s_idx, ang in enumerate(seed_angles):
        p_start = pt(0.456, ang)
        p_mid = pt(0.290, ang + 0.06 * (1 if s_idx % 2 == 0 else -1))
        p_in = pt(0.145, ang - 0.04 * (1 if s_idx % 2 == 0 else -1))
        draw_jagged_rift(d_core, p_start, p_mid, w_med, s_idx * 7 + 1, jag=0.014)
        draw_jagged_rift(d_core, p_mid, p_in, w_thin, s_idx * 7 + 2, jag=0.012)
        draw_jagged_rift(d_glow, p_start, p_mid, round(w_med * 2.2), s_idx * 7 + 1, jag=0.014)
        # Side fork
        p_fork = pt(0.245, ang + (0.24 if s_idx % 2 == 0 else -0.24))
        draw_jagged_rift(d_core, p_mid, p_fork, w_thin, s_idx * 7 + 3, jag=0.010)

    # 6. Central Demon Eye Seal (radius 0.132, bolder outline + crisp slit pupil)
    draw_ring(d_core, 0.132, round(w_med * 1.15))
    draw_ring(d_glow, 0.132, round(w_med * 1.9), fill=210)
    # Almond eye curve
    top_arc = []
    bot_arc = []
    for k in range(25):
        t = (k / 24.0) * 2.0 - 1.0  # -1..1
        ex = (CENTER_X + t * 0.112) * HI_RES
        arch = (1.0 - t * t) * 0.058 * HI_RES
        top_arc.append((ex, CENTER_Y * HI_RES - arch))
        bot_arc.append((ex, CENTER_Y * HI_RES + arch))
    draw_polyline(d_core, top_arc, round(w_med * 1.15))
    draw_polyline(d_core, bot_arc, round(w_med * 1.15))
    # Slit pupil
    pupil_pts = [
        (CENTER_X * HI_RES, (CENTER_Y - 0.052) * HI_RES),
        ((CENTER_X + 0.020) * HI_RES, CENTER_Y * HI_RES),
        (CENTER_X * HI_RES, (CENTER_Y + 0.052) * HI_RES),
        ((CENTER_X - 0.020) * HI_RES, CENTER_Y * HI_RES),
        (CENTER_X * HI_RES, (CENTER_Y - 0.052) * HI_RES),
    ]
    d_core.polygon(pupil_pts, fill=255)
    d_glow.polygon(pupil_pts, fill=240)

    # 7. Supersample down to FINAL_RES (1024x1024) and shade dark blood edge -> crimson -> hot blood-white core
    core_small = core_mask.resize((FINAL_RES, FINAL_RES), Image.Resampling.LANCZOS)
    glow_small = glow_mask.filter(ImageFilter.GaussianBlur(radius=HI_RES * 0.0075)).resize(
        (FINAL_RES, FINAL_RES), Image.Resampling.LANCZOS
    )
    soft_halo = core_mask.filter(ImageFilter.GaussianBlur(radius=HI_RES * 0.0028)).resize(
        (FINAL_RES, FINAL_RES), Image.Resampling.LANCZOS
    )

    rgba = Image.new("RGBA", (FINAL_RES, FINAL_RES), (0, 0, 0, 0))
    c_px = core_small.load()
    g_px = glow_small.load()
    h_px = soft_halo.load()
    out_px = rgba.load()

    for y in range(FINAL_RES):
        dy = (y + 0.5) / FINAL_RES - CENTER_Y
        for x in range(FINAL_RES):
            dx = (x + 0.5) / FINAL_RES - CENTER_X
            dist_c = math.hypot(dx, dy)
            c = c_px[x, y] / 255.0
            g = g_px[x, y] / 255.0
            h = h_px[x, y] / 255.0
            alpha = min(1.0, max(c, h * 0.94, g * 0.42))
            if alpha < 0.015:
                continue

            # Dark blood edge (110,6,14) -> saturated crimson (235,16,26) -> bright blood core (255,78,72) -> crisp hot core (255,224,215)
            radial = max(0.0, 1.0 - dist_c / 0.48)
            heat = min(1.0, c * 0.68 + (c * c) * 0.32 + radial * 0.10 * c)
            if heat < 0.42:
                t = heat / 0.42
                r = int(110 + (235 - 110) * t)
                gr = int(6 + (16 - 6) * t)
                b = int(14 + (26 - 14) * t)
            elif heat < 0.84:
                t = (heat - 0.42) / 0.42
                r = int(235 + (255 - 235) * t)
                gr = int(16 + (78 - 16) * t)
                b = int(26 + (72 - 26) * t)
            else:
                t = (heat - 0.84) / 0.16
                r = 255
                gr = int(78 + (224 - 78) * t)
                b = int(72 + (215 - 72) * t)

            out_px[x, y] = (r, gr, b, int(round(alpha * 255)))

    # Dark preview composite for visual inspection
    preview = Image.new("RGBA", (FINAL_RES, FINAL_RES), (24, 16, 22, 255))
    preview.alpha_composite(rgba)
    return rgba, preview


def bake_topology(sigil: Image.Image) -> dict:
    """Bake 96x96 multi-rift geodesic spread topology matching the PNG alpha mask."""
    alpha_full = sigil.getchannel("A")
    # Max-pool blocks onto 96x96 so thin strokes remain crisp and connected
    px_full = alpha_full.load()
    active_grid = [[False] * GRID_SIZE for _ in range(GRID_SIZE)]
    for gy in range(GRID_SIZE):
        y0 = gy * FINAL_RES // GRID_SIZE
        y1 = max(y0 + 1, (gy + 1) * FINAL_RES // GRID_SIZE)
        for gx in range(GRID_SIZE):
            x0 = gx * FINAL_RES // GRID_SIZE
            x1 = max(x0 + 1, (gx + 1) * FINAL_RES // GRID_SIZE)
            peak = 0
            total = 0
            count = 0
            for y in range(y0, y1):
                for x in range(x0, x1):
                    v = px_full[x, y]
                    if v > peak:
                        peak = v
                    total += v
                    count += 1
            mean_v = total / max(1, count)
            if peak >= 92 or mean_v >= 36:
                active_grid[gy][gx] = True

    active_coords = [(gx, gy) for gy in range(GRID_SIZE) for gx in range(GRID_SIZE) if active_grid[gy][gx]]
    if len(active_coords) < TOTAL_CELLS:
        raise RuntimeError(f"Active sigil cells too sparse: {len(active_coords)}")

    # 4 perimeter/junction rift seed points snapped to nearest active pixels
    desired_seeds = [
        (0.50, 0.08),  # Top rift
        (0.86, 0.71),  # Bottom-right rift
        (0.14, 0.71),  # Bottom-left rift
        (0.50, 0.90),  # Bottom rift
    ]
    seeds: list[tuple[int, int]] = []
    for su, sv in desired_seeds:
        tx, ty = su * (GRID_SIZE - 1), sv * (GRID_SIZE - 1)
        nearest = min(active_coords, key=lambda c: (c[0] - tx) ** 2 + (c[1] - ty) ** 2)
        seeds.append(nearest)

    # Multi-source Dijkstra/BFS over active pixels (bridging any disconnected islands)
    dist_map: dict[tuple[int, int], float] = {}
    owner_map: dict[tuple[int, int], int] = {}
    heap: list[tuple[float, int, int, int]] = []
    for s_idx, (sx, sy) in enumerate(seeds):
        dist_map[(sx, sy)] = 0.0
        owner_map[(sx, sy)] = s_idx
        heapq.heappush(heap, (0.0, s_idx, sx, sy))

    nbr_steps = [
        (-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0),
        (-1, -1, 1.414), (1, -1, 1.414), (-1, 1, 1.414), (1, 1, 1.414),
    ]

    def drain_heap() -> None:
        while heap:
            d, s_idx, cx, cy = heapq.heappop(heap)
            if d > dist_map.get((cx, cy), math.inf):
                continue
            for dx, dy, step_cost in nbr_steps:
                nx, ny = cx + dx, cy + dy
                if 0 <= nx < GRID_SIZE and 0 <= ny < GRID_SIZE and active_grid[ny][nx]:
                    nd = d + step_cost
                    if nd < dist_map.get((nx, ny), math.inf):
                        dist_map[(nx, ny)] = nd
                        owner_map[(nx, ny)] = s_idx
                        heapq.heappush(heap, (nd, s_idx, nx, ny))

    drain_heap()
    # Bridge any disconnected island to closest reached active pixel
    unreached = [c for c in active_coords if c not in dist_map]
    while unreached:
        reached_list = list(dist_map.keys())
        best_pair = None
        best_d2 = math.inf
        for ux, uy in unreached:
            for rx, ry in reached_list:
                d2 = (ux - rx) ** 2 + (uy - ry) ** 2
                if d2 < best_d2:
                    best_d2 = d2
                    best_pair = ((ux, uy), (rx, ry))
        assert best_pair is not None
        (ux, uy), (rx, ry) = best_pair
        base_d = dist_map[(rx, ry)] + math.sqrt(best_d2)
        owner = owner_map[(rx, ry)]
        dist_map[(ux, uy)] = base_d
        owner_map[(ux, uy)] = owner
        heapq.heappush(heap, (base_d, owner, ux, uy))
        drain_heap()
        unreached = [c for c in active_coords if c not in dist_map]

    # Partition each of the 4 rift territories into 24 geodesic layers -> 96 interleaved cells:
    # cellId = layer * 4 + seedIdx + 1 (so cellIds 1..4 are the 4 rift origins!)
    cell_pixels: dict[int, list[tuple[int, int, float]]] = {i: [] for i in range(1, TOTAL_CELLS + 1)}
    pixel_cell = [[0] * GRID_SIZE for _ in range(GRID_SIZE)]
    pixel_spread = [[0] * GRID_SIZE for _ in range(GRID_SIZE)]

    for s_idx in range(NUM_SEEDS):
        bucket = [(gx, gy, dist_map[(gx, gy)]) for gx, gy in active_coords if owner_map[(gx, gy)] == s_idx]
        bucket.sort(key=lambda item: (item[2], math.atan2(item[1] - GRID_SIZE * CENTER_Y, item[0] - GRID_SIZE * CENTER_X)))
        n = len(bucket)
        for idx, (gx, gy, d) in enumerate(bucket):
            layer = min(LAYERS_PER_SEED - 1, (idx * LAYERS_PER_SEED) // max(1, n))
            cid = layer * NUM_SEEDS + s_idx + 1
            cell_pixels[cid].append((gx, gy, d))
            pixel_cell[gy][gx] = cid

    # Guarantee every cell 1..96 is non-empty and build local spread order 0..255 + adjacency
    neighbors: dict[int, set[int]] = {i: set() for i in range(1, TOTAL_CELLS + 1)}
    for gy in range(GRID_SIZE):
        for gx in range(GRID_SIZE):
            cid = pixel_cell[gy][gx]
            if cid == 0:
                continue
            for dx, dy, _ in nbr_steps:
                nx, ny = gx + dx, gy + dy
                if 0 <= nx < GRID_SIZE and 0 <= ny < GRID_SIZE:
                    ncid = pixel_cell[ny][nx]
                    if ncid != 0 and ncid != cid:
                        neighbors[cid].add(ncid)

    cell_meta = []
    for cid in range(1, TOTAL_CELLS + 1):
        plist = cell_pixels[cid]
        if not plist:
            raise RuntimeError(f"Empty sigil cell {cid}")
        plist.sort(key=lambda item: item[2])
        min_d = plist[0][2]
        max_d = plist[-1][2]
        span_d = max(1e-4, max_d - min_d)
        sum_u = 0.0
        sum_v = 0.0
        for idx, (gx, gy, d) in enumerate(plist):
            t = (d - min_d) / span_d if max_d > min_d else idx / max(1, len(plist) - 1)
            pixel_spread[gy][gx] = max(0, min(255, round(t * 255)))
            sum_u += (gx + 0.5) / GRID_SIZE
            sum_v += (gy + 0.5) / GRID_SIZE
        cu = sum_u / len(plist)
        cv = sum_v / len(plist)
        nbrs = sorted(neighbors[cid])
        cell_meta.append({
            "id": cid,
            "u": round(cu, 5),
            "v": round(cv, 5),
            "neighbors": nbrs,
        })

    cell_bytes = bytearray(GRID_SIZE * GRID_SIZE)
    spread_bytes = bytearray(GRID_SIZE * GRID_SIZE)
    for gy in range(GRID_SIZE):
        row = gy * GRID_SIZE
        for gx in range(GRID_SIZE):
            cell_bytes[row + gx] = pixel_cell[gy][gx]
            spread_bytes[row + gx] = pixel_spread[gy][gx]

    return {
        "cellMapB64": base64.b64encode(bytes(cell_bytes)).decode("ascii"),
        "spreadMapB64": base64.b64encode(bytes(spread_bytes)).decode("ascii"),
        "cells": cell_meta,
        "seedCellIds": [1, 2, 3, 4],
    }


def bake_micro_topology(sigil: Image.Image) -> dict:
    """Bake 64x64 pixel-accurate micro-cell bitmap and 4-rift geodesic spread order."""
    alpha_full = sigil.getchannel("A")
    px_full = alpha_full.load()
    active_grid = [[False] * MICRO_GRID_SIZE for _ in range(MICRO_GRID_SIZE)]
    for gy in range(MICRO_GRID_SIZE):
        y0 = gy * FINAL_RES // MICRO_GRID_SIZE
        y1 = max(y0 + 1, (gy + 1) * FINAL_RES // MICRO_GRID_SIZE)
        for gx in range(MICRO_GRID_SIZE):
            x0 = gx * FINAL_RES // MICRO_GRID_SIZE
            x1 = max(x0 + 1, (gx + 1) * FINAL_RES // MICRO_GRID_SIZE)
            peak = 0
            total = 0
            count = 0
            for y in range(y0, y1):
                for x in range(x0, x1):
                    v = px_full[x, y]
                    if v > peak:
                        peak = v
                    total += v
                    count += 1
            mean_v = total / max(1, count)
            if peak >= 85 or mean_v >= 32:
                active_grid[gy][gx] = True

    active_coords = [(gx, gy) for gy in range(MICRO_GRID_SIZE) for gx in range(MICRO_GRID_SIZE) if active_grid[gy][gx]]
    if len(active_coords) < 200 or len(active_coords) > 65535:
        raise RuntimeError(f"Unexpected micro cell count: {len(active_coords)}")

    desired_seeds = [
        (0.50, 0.08),
        (0.86, 0.71),
        (0.14, 0.71),
        (0.50, 0.90),
    ]
    seeds: list[tuple[int, int]] = []
    for su, sv in desired_seeds:
        tx, ty = su * (MICRO_GRID_SIZE - 1), sv * (MICRO_GRID_SIZE - 1)
        nearest = min(active_coords, key=lambda c: (c[0] - tx) ** 2 + (c[1] - ty) ** 2)
        seeds.append(nearest)

    dist_map: dict[tuple[int, int], float] = {}
    owner_map: dict[tuple[int, int], int] = {}
    heap: list[tuple[float, int, int, int]] = []
    for s_idx, (sx, sy) in enumerate(seeds):
        dist_map[(sx, sy)] = 0.0
        owner_map[(sx, sy)] = s_idx
        heapq.heappush(heap, (0.0, s_idx, sx, sy))

    nbr_steps = [
        (-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0),
        (-1, -1, 1.414), (1, -1, 1.414), (-1, 1, 1.414), (1, 1, 1.414),
    ]

    def drain_heap() -> None:
        while heap:
            d, s_idx, cx, cy = heapq.heappop(heap)
            if d > dist_map.get((cx, cy), math.inf):
                continue
            for dx, dy, step_cost in nbr_steps:
                nx, ny = cx + dx, cy + dy
                if 0 <= nx < MICRO_GRID_SIZE and 0 <= ny < MICRO_GRID_SIZE and active_grid[ny][nx]:
                    nd = d + step_cost
                    if nd < dist_map.get((nx, ny), math.inf):
                        dist_map[(nx, ny)] = nd
                        owner_map[(nx, ny)] = s_idx
                        heapq.heappush(heap, (nd, s_idx, nx, ny))

    drain_heap()
    unreached = [c for c in active_coords if c not in dist_map]
    while unreached:
        reached_list = list(dist_map.keys())
        best_pair = None
        best_d2 = math.inf
        for ux, uy in unreached:
            for rx, ry in reached_list:
                d2 = (ux - rx) ** 2 + (uy - ry) ** 2
                if d2 < best_d2:
                    best_d2 = d2
                    best_pair = ((ux, uy), (rx, ry))
        assert best_pair is not None
        (ux, uy), (rx, ry) = best_pair
        base_d = dist_map[(rx, ry)] + math.sqrt(best_d2)
        owner = owner_map[(rx, ry)]
        dist_map[(ux, uy)] = base_d
        owner_map[(ux, uy)] = owner
        heapq.heappush(heap, (base_d, owner, ux, uy))
        drain_heap()
        unreached = [c for c in active_coords if c not in dist_map]

    # Interleave 4 rift branches by geodesic step so microIds 1..4 are the 4 rift seeds
    ordered = sorted(
        active_coords,
        key=lambda c: (round(dist_map[c] * 2.0), owner_map[c], dist_map[c], c[1], c[0]),
    )
    micro_total = len(ordered)
    micro_grid = [[0] * MICRO_GRID_SIZE for _ in range(MICRO_GRID_SIZE)]
    coord_bytes = bytearray(micro_total * 2)
    for idx, (gx, gy) in enumerate(ordered):
        mid = idx + 1
        micro_grid[gy][gx] = mid
        coord_bytes[idx * 2] = gx
        coord_bytes[idx * 2 + 1] = gy

    map_bytes = bytearray(MICRO_GRID_SIZE * MICRO_GRID_SIZE * 2)
    for gy in range(MICRO_GRID_SIZE):
        row = gy * MICRO_GRID_SIZE
        for gx in range(MICRO_GRID_SIZE):
            struct.pack_into("<H", map_bytes, (row + gx) * 2, micro_grid[gy][gx])

    print(f"Baked micro topology: {MICRO_GRID_SIZE}x{MICRO_GRID_SIZE}, MicroTotal={micro_total}")
    return {
        "microGridSize": MICRO_GRID_SIZE,
        "microTotal": micro_total,
        "microMapB64": base64.b64encode(bytes(map_bytes)).decode("ascii"),
        "microCoordsB64": base64.b64encode(bytes(coord_bytes)).decode("ascii"),
    }


def upload_sigil_png(png_path: Path, api_key_env: str = "SIXCUBE_ROBLOX_OPENCLOUD_KEY") -> str:
    api_key = os.environ.get(api_key_env) or os.environ.get("SIXCUBE_ROBLOX_OPENCLOUD_KEY") or os.environ.get("ROBLOX_API_KEY")
    if not api_key:
        raise RuntimeError(f"Missing {api_key_env} / SIXCUBE_ROBLOX_OPENCLOUD_KEY / ROBLOX_API_KEY")

    digest = hashlib.sha256(png_path.read_bytes()).hexdigest()
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8")) if MANIFEST_PATH.exists() else {}
    entry = manifest.get("CrimsonSeal", {})
    if entry.get("sha256") == digest and entry.get("imageAssetId"):
        print(f"Reusing uploaded sigil asset: rbxassetid://{entry['imageAssetId']}")
        return f"rbxassetid://{entry['imageAssetId']}"

    headers = {"x-api-key": api_key}
    payload = {
        "assetType": "Decal",
        "displayName": "DemonShop_WallRitual_CrimsonSeal",
        "description": "High-resolution crimson summoning wall ritual sigil RGBA texture",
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
        raise RuntimeError(f"Open Cloud upload failed HTTP {resp.status_code}: {resp.text[:1000]}")

    op_path = resp.json()["path"].lstrip("/")
    if op_path.startswith("operations/"):
        op_path = "assets/v1/" + op_path

    result = None
    for _ in range(30):
        poll = requests.get(f"{API_BASE}/{op_path}", headers=headers, timeout=30)
        poll.raise_for_status()
        data = poll.json()
        if data.get("done"):
            if "error" in data:
                raise RuntimeError(f"Open Cloud operation error: {data['error']}")
            result = data.get("response", {})
            break
        time.sleep(2)
    if not result:
        raise RuntimeError("Open Cloud upload polling timed out")

    decal_id = str(result.get("assetId") or result.get("path", "").split("/")[-1])
    image_id = decal_id
    dl = requests.get(f"{API_BASE}/asset-delivery-api/v1/assetId/{decal_id}", headers=headers, timeout=30)
    if dl.ok:
        loc = dl.json().get("location")
        if loc:
            xml_resp = requests.get(loc, timeout=30)
            if xml_resp.ok:
                m = re.search(rb"id=(\d+)", xml_resp.content)
                if m:
                    image_id = m.group(1).decode("ascii")

    manifest["CrimsonSeal"] = {
        "sha256": digest,
        "decalAssetId": decal_id,
        "imageAssetId": image_id,
        "uri": f"rbxassetid://{image_id}",
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Uploaded CrimsonSeal: Decal={decal_id}, Image=rbxassetid://{image_id}")
    return f"rbxassetid://{image_id}"


def write_luau(texture_uri: str, topo: dict, micro: dict) -> None:
    lines = [
        "-- 墙阵猩红恶魔契约法阵高精纹理资源与 96 格 / 64×64 微格多裂隙脉络拓扑数据（由 bake_wall_ritual_sigil.py 生成）",
        "--!strict",
        "",
        "export type SigilCell = {",
        "\tid: number,",
        "\tu: number,",
        "\tv: number,",
        "\tneighbors: { number },",
        "}",
        "",
        "local ALPHABET = \"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/\"",
        "local DECODE_MAP: { [number]: number } = {}",
        "for i = 1, #ALPHABET do",
        "\tDECODE_MAP[string.byte(ALPHABET, i)] = i - 1",
        "end",
        "",
        "local function DecodeBase64(text: string, expectedBytes: number): buffer",
        "\tlocal out = buffer.create(expectedBytes)",
        "\tlocal write = 0",
        "\tlocal length = #text",
        "\tlocal i = 1",
        "\twhile i <= length and write < expectedBytes do",
        "\t\tlocal c1 = DECODE_MAP[string.byte(text, i)] or 0",
        "\t\tlocal c2 = DECODE_MAP[string.byte(text, i + 1)] or 0",
        "\t\tlocal b3 = string.byte(text, i + 2)",
        "\t\tlocal b4 = string.byte(text, i + 3)",
        "\t\tlocal c3 = if b3 then DECODE_MAP[b3] else nil",
        "\t\tlocal c4 = if b4 then DECODE_MAP[b4] else nil",
        "\t\tlocal n = bit32.bor(bit32.lshift(c1, 18), bit32.lshift(c2, 12), bit32.lshift(c3 or 0, 6), c4 or 0)",
        "\t\tbuffer.writeu8(out, write, bit32.band(bit32.rshift(n, 16), 255))",
        "\t\twrite += 1",
        "\t\tif c3 ~= nil and write < expectedBytes then",
        "\t\t\tbuffer.writeu8(out, write, bit32.band(bit32.rshift(n, 8), 255))",
        "\t\t\twrite += 1",
        "\t\tend",
        "\t\tif c4 ~= nil and write < expectedBytes then",
        "\t\t\tbuffer.writeu8(out, write, bit32.band(n, 255))",
        "\t\t\twrite += 1",
        "\t\tend",
        "\t\ti += 4",
        "\tend",
        "\treturn out",
        "end",
        "",
        f"local GRID_SIZE = {GRID_SIZE}",
        "local EXPECTED_BYTES = GRID_SIZE * GRID_SIZE",
        "",
        "local CELLS: { SigilCell } = {",
    ]
    for cell in topo["cells"]:
        nbrs_str = ", ".join(str(n) for n in cell["neighbors"])
        lines.append(
            f"\t{{ id = {cell['id']}, u = {cell['u']:.5f}, v = {cell['v']:.5f}, neighbors = {{ {nbrs_str} }} }},"
        )
    lines.extend([
        "}",
        "",
        "local WallRitualSigilData = {",
        f'\tTextureUri = "{texture_uri}",',
        "\tGridSize = GRID_SIZE,",
        f"\tTotalCells = {TOTAL_CELLS},",
        "\tSeedCellIds = { 1, 2, 3, 4 },",
        f'\tCellMap = DecodeBase64("{topo["cellMapB64"]}", EXPECTED_BYTES),',
        f'\tSpreadMap = DecodeBase64("{topo["spreadMapB64"]}", EXPECTED_BYTES),',
        "\tCells = CELLS,",
        f"\tMicroGridSize = {micro['microGridSize']},",
        f"\tMicroTotal = {micro['microTotal']},",
        "\tMicroSeedIds = { 1, 2, 3, 4 },",
        f'\tMicroMap = DecodeBase64("{micro["microMapB64"]}", {micro["microGridSize"] * micro["microGridSize"] * 2}),',
        f'\tMicroCoords = DecodeBase64("{micro["microCoordsB64"]}", {micro["microTotal"] * 2}),',
        "}",
        "",
        "return WallRitualSigilData",
        "",
    ])
    LUAU_OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {LUAU_OUT}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upload", action="store_true")
    parser.add_argument("--api-key-env", type=str, default="SIXCUBE_ROBLOX_OPENCLOUD_KEY")
    args = parser.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sigil, preview = build_sigil_images()
    sigil.save(SIGIL_PNG)
    preview.save(PREVIEW_PNG)
    print(f"Saved {SIGIL_PNG} and {PREVIEW_PNG}")

    topo = bake_topology(sigil)
    micro = bake_micro_topology(sigil)
    uri = ""
    if args.upload:
        uri = upload_sigil_png(SIGIL_PNG, args.api_key_env)
    elif MANIFEST_PATH.exists():
        manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
        uri = manifest.get("CrimsonSeal", {}).get("uri", "")

    write_luau(uri, topo, micro)


if __name__ == "__main__":
    main()
