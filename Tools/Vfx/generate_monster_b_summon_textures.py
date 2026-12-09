"""Generate custom RGBA textures and 4x4 Flipbook for Monster B Abyssal Rift Summon VFX.

All luminous textures use pure white RGB with clean alpha falloff so Roblox ColorSequence
tints cleanly without dark-fringe bilinear artifacts.

Textures generated into Assets/Vfx/MonsterBSummon/textures/:
  1. abyss_mist_flipbook_4x4.png (1024x1024, 4x4 viscous dark mist flipbook)
  2. abyss_rift_crack.png (512x512, radial jagged abyssal rift crack noise)
  3. abyss_crimson_vein.png (512x256, dark crimson tendril/energy vein beam)
  4. abyss_collapse_ring.png (512x512, distorted implosion / shockwave vortex ring)
"""
from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TEX_DIR = ROOT / "Assets/Vfx/MonsterBSummon/textures"
TEX_DIR.mkdir(parents=True, exist_ok=True)


def fbm_noise(h: int, w: int, seed: int, octaves: int = 4) -> np.ndarray:
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 1.0
    total_amp = 0.0
    for oct_idx in range(octaves):
        grid_h = max(4, (4 << oct_idx))
        grid_w = max(4, int(round(grid_h * (w / h))))
        base = rng.random((grid_h, grid_w), dtype=np.float32)
        img = Image.fromarray((base * 255.0).astype(np.uint8), mode="L").resize((w, h), Image.Resampling.BICUBIC)
        acc += (np.asarray(img, dtype=np.float32) / 255.0) * amp
        total_amp += amp
        amp *= 0.5
    acc /= max(1e-6, total_amp)
    acc = (acc - acc.min()) / max(1e-6, acc.max() - acc.min())
    return acc


def save_rgba(filename: str, rgb: np.ndarray, alpha: np.ndarray) -> Path:
    a_clamped = np.clip(alpha, 0.0, 1.0)
    rgb_clamped = np.clip(rgb, 0.0, 1.0)
    rgba = np.zeros((rgb_clamped.shape[0], rgb_clamped.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = (rgb_clamped * 255.0 + 0.5).astype(np.uint8)
    rgba[..., 3] = (a_clamped * 255.0 + 0.5).astype(np.uint8)
    out = TEX_DIR / filename
    Image.fromarray(rgba, mode="RGBA").save(out)
    return out


def make_abyss_mist_flipbook_4x4() -> Path:
    """1024x1024 (4x4 grid of 256x256): thick viscous churning dark mist puffs."""
    sheet = 1024
    cell = 256
    alpha_full = np.zeros((sheet, sheet), dtype=np.float32)
    rgb_val = np.ones((sheet, sheet), dtype=np.float32) * 0.85
    y, x = np.mgrid[0:cell, 0:cell].astype(np.float32)
    nx = (x / (cell - 1)) * 2.0 - 1.0
    ny = (y / (cell - 1)) * 2.0 - 1.0
    r = np.sqrt(nx ** 2 + ny ** 2)
    theta = np.arctan2(ny, nx)
    box_guard = np.clip(1.0 - (np.maximum(np.abs(nx), np.abs(ny)) / 0.90) ** 8.0, 0.0, 1.0)

    n1 = fbm_noise(cell, cell, seed=701, octaves=5)
    n2 = fbm_noise(cell, cell, seed=702, octaves=4)

    for idx in range(16):
        row, col = divmod(idx, 4)
        t = idx / 15.0
        swirl_ang = theta + 0.8 * t + (n2 - 0.5) * 1.4
        tendril = 0.5 + 0.5 * np.sin(swirl_ang * 4.0 + n1 * 3.0)
        scale_r = 0.30 + 0.54 * (t ** 0.65)
        billow = n1 * (1.0 - 0.55 * t) + n2 * (0.55 * t)
        density = np.clip((billow * 1.45 + tendril * 0.25 - 0.28 - 0.30 * t), 0.0, 1.0)
        envelope = np.exp(-((r / scale_r) ** 2) * 1.45)
        hollow = 1.0 - 0.45 * (t ** 1.15) * np.exp(-(r ** 2) / (0.05 + 0.14 * t))
        fade = min(1.0, (idx + 1) / 2.2) * ((1.0 - t) ** 0.72)
        frame_alpha = np.clip(density * envelope * hollow * fade * box_guard * 1.30, 0.0, 1.0)
        alpha_full[row * cell : (row + 1) * cell, col * cell : (col + 1) * cell] = frame_alpha
        rgb_val[row * cell : (row + 1) * cell, col * cell : (col + 1) * cell] = 0.76 + 0.24 * billow

    rgb = np.stack([rgb_val, rgb_val, rgb_val], axis=-1)
    return save_rgba("abyss_mist_flipbook_4x4.png", rgb, alpha_full)


def make_abyss_rift_crack() -> Path:
    """512x512 radial jagged abyssal rift crack burst texture."""
    size = 512
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (x / (size - 1)) * 2.0 - 1.0
    ny = (y / (size - 1)) * 2.0 - 1.0
    r = np.sqrt(nx ** 2 + ny ** 2)
    theta = np.arctan2(ny, nx)
    noise = fbm_noise(size, size, seed=801, octaves=5)
    fine = fbm_noise(size, size, seed=802, octaves=6)

    spokes = np.abs(np.sin(theta * 6.0 + (noise - 0.5) * 2.8)) ** 4.5
    secondary = np.abs(np.cos(theta * 11.0 - (fine - 0.5) * 3.2)) ** 6.0
    core_ring = np.exp(-((r - 0.34 - 0.14 * (noise - 0.5)) ** 2) / 0.035)
    fissures = (spokes * 0.9 + secondary * 0.65) * np.exp(-((r - 0.42) ** 2) / 0.12)
    outer_fade = np.clip(1.0 - (r / 0.94) ** 4.0, 0.0, 1.0)

    alpha = np.clip((core_ring * 0.85 + fissures * 1.15) * (0.65 + 0.35 * fine) * outer_fade, 0.0, 1.0)
    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("abyss_rift_crack.png", rgb, alpha)


def make_abyss_crimson_vein() -> Path:
    """512x256 dark crimson fibrous vein/tendril energy beam texture."""
    h, w = 256, 512
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u = x / (w - 1)
    v = (y / (h - 1)) * 2.0 - 1.0

    n1 = fbm_noise(h, w, seed=901, octaves=5)
    n2 = fbm_noise(h, w, seed=902, octaves=4)
    wiggle = 0.16 * np.sin(u * math.pi * 5.0) + 0.14 * (n1 - 0.5)
    vein_main = np.exp(-((v - wiggle) ** 2) / 0.038)
    vein_side1 = 0.60 * np.exp(-((v - 0.34 + 0.10 * (n2 - 0.5)) ** 2) / 0.022)
    vein_side2 = 0.60 * np.exp(-((v + 0.34 + 0.10 * (n2 - 0.5)) ** 2) / 0.022)
    u_env = np.maximum(0.0, np.sin(np.clip(u, 0.0, 1.0) * math.pi)) ** 0.35
    v_edge = np.clip(1.0 - np.abs(v) ** 3.0, 0.0, 1.0)

    alpha = np.clip((vein_main + vein_side1 + vein_side2) * u_env * v_edge * (0.72 + 0.35 * n1), 0.0, 1.0)
    rgb = np.ones((h, w, 3), dtype=np.float32)
    return save_rgba("abyss_crimson_vein.png", rgb, alpha)


def make_abyss_collapse_ring() -> Path:
    """512x512 twisted inward implosion / abyssal vortex ring texture."""
    size = 512
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (x / (size - 1)) * 2.0 - 1.0
    ny = (y / (size - 1)) * 2.0 - 1.0
    r = np.sqrt(nx ** 2 + ny ** 2)
    theta = np.arctan2(ny, nx)
    noise = fbm_noise(size, size, seed=951, octaves=5)

    spiral = 0.5 + 0.5 * np.sin(theta * 5.0 + r * 7.5 + (noise - 0.5) * 3.0)
    ring_band = np.exp(-((r - 0.54 - 0.09 * (noise - 0.5)) ** 2) / 0.022)
    inner_halo = 0.45 * np.exp(-((r - 0.46) ** 2) / 0.065) * spiral
    outer_fade = np.clip(1.0 - (r / 0.94) ** 6.0, 0.0, 1.0)

    alpha = np.clip((ring_band * (0.7 + 0.45 * spiral) + inner_halo) * outer_fade, 0.0, 1.0)
    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("abyss_collapse_ring.png", rgb, alpha)


def main() -> None:
    generated = [
        make_abyss_mist_flipbook_4x4(),
        make_abyss_rift_crack(),
        make_abyss_crimson_vein(),
        make_abyss_collapse_ring(),
    ]
    for path in generated:
        print(f"Generated: {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
