"""Generate custom RGBA textures and 4x4 Flipbooks for Monster Attack VFX.

All luminous textures use pure white RGB with clean alpha falloff so Roblox ColorSequence
tints each monster theme (MonsterA cyan/enraged-violet, MonsterB fiery-red, MonsterC abyssal-crimson)
without dark-fringe bilinear artifacts.
"""
from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TEX_DIR = ROOT / "Assets/Vfx/MonsterAttack/textures"
TEX_DIR.mkdir(parents=True, exist_ok=True)


def fbm_noise(h: int, w: int, seed: int, octaves: int = 4) -> np.ndarray:
    """Fast tileable-friendly multi-octave value noise via bilinear upsampling."""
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


def make_claw_beam_energy() -> Path:
    # 512x256 horizontal energy vein for ForearmLight / ClawLight Beam
    h, w = 256, 512
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u = x / (w - 1)
    v = (y / (h - 1)) * 2.0 - 1.0  # -1..1

    noise = fbm_noise(h, w, seed=101, octaves=4)
    wiggle = 0.14 * np.sin(u * math.pi * 6.0) + 0.12 * (noise - 0.5)
    core = np.exp(-((v - wiggle) ** 2) / 0.045)
    halo = 0.55 * np.exp(-((v - wiggle * 0.5) ** 2) / 0.22)
    streak = 0.40 * np.exp(-((np.abs(v) - 0.35 - 0.08 * (noise - 0.5)) ** 2) / 0.025)
    u_env = np.maximum(0.0, np.sin(np.clip(u, 0.0, 1.0) * math.pi)) ** 0.35
    v_edge = np.clip(1.0 - np.abs(v), 0.0, 1.0) ** 0.6

    alpha = np.clip((core + halo + streak) * u_env * v_edge * (0.75 + 0.35 * noise), 0.0, 1.0)
    rgb = np.ones((h, w, 3), dtype=np.float32)
    return save_rgba("claw_beam_energy.png", rgb, alpha)


def make_claw_trail_slash() -> Path:
    # 512x256 sharp 3-ribbed claw trail with crisp leading edge (u near 0->1)
    h, w = 256, 512
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u = x / (w - 1)  # 0=head, 1=tail
    v = (y / (h - 1)) * 2.0 - 1.0

    noise = fbm_noise(h, w, seed=202, octaves=4)
    r1 = np.exp(-((v - 0.0 + 0.04 * (noise - 0.5)) ** 2) / 0.018)
    r2 = 0.85 * np.exp(-((v - 0.44 + 0.05 * (noise - 0.5)) ** 2) / 0.015)
    r3 = 0.85 * np.exp(-((v + 0.44 + 0.05 * (noise - 0.5)) ** 2) / 0.015)
    veil = 0.28 * np.exp(-(v ** 2) / 0.35) * (0.5 + 0.5 * noise)

    head_fade = np.clip(u / 0.06, 0.0, 1.0)
    tail_fade = np.clip(1.0 - u, 0.0, 1.0) ** 1.45
    v_edge = np.clip(1.0 - np.abs(v) ** 4.0, 0.0, 1.0)
    alpha = np.clip((r1 + r2 + r3 + veil) * head_fade * tail_fade * v_edge, 0.0, 1.0)
    rgb = np.ones((h, w, 3), dtype=np.float32)
    return save_rgba("claw_trail_slash.png", rgb, alpha)


def make_dark_smoke_trail() -> Path:
    # 512x256 billowing dark twin trail texture
    h, w = 256, 512
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u = x / (w - 1)
    v = (y / (h - 1)) * 2.0 - 1.0

    n1 = fbm_noise(h, w, seed=303, octaves=5)
    n2 = fbm_noise(h, w, seed=304, octaves=3)
    wisp = np.clip((n1 * 0.7 + n2 * 0.3) * 1.45 - 0.25, 0.0, 1.0)
    v_mask = np.exp(-(v ** 2) / 0.28) * np.clip(1.0 - np.abs(v), 0.0, 1.0) ** 0.7
    u_mask = np.clip(u / 0.08, 0.0, 1.0) * (np.clip(1.0 - u, 0.0, 1.0) ** 1.15)
    alpha = np.clip(wisp * v_mask * u_mask * 1.15, 0.0, 1.0)
    # Soft mid-bright grayscale so tinting to dark colors works cleanly without hard edges
    val = 0.78 + 0.22 * n1
    rgb = np.stack([val, val, val], axis=-1)
    return save_rgba("dark_smoke_trail.png", rgb, alpha)


def make_flash_core() -> Path:
    # 512x512 sharp 4-point star + radial bloom core
    size = 512
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (x / (size - 1)) * 2.0 - 1.0
    ny = (y / (size - 1)) * 2.0 - 1.0
    r = np.sqrt(nx ** 2 + ny ** 2)

    radial = np.exp(-(r ** 2) / 0.032) + 0.45 * np.exp(-(r ** 2) / 0.14)
    star_h = np.exp(-(ny ** 2) / 0.0022) * np.exp(-(nx ** 2) / 0.30)
    star_v = np.exp(-(nx ** 2) / 0.0022) * np.exp(-(ny ** 2) / 0.30)
    diag1 = 0.45 * np.exp(-(((nx + ny) * 0.707) ** 2) / 0.003) * np.exp(-(r ** 2) / 0.14)
    diag2 = 0.45 * np.exp(-(((nx - ny) * 0.707) ** 2) / 0.003) * np.exp(-(r ** 2) / 0.14)

    border = np.clip(1.0 - (r / 0.96) ** 6.0, 0.0, 1.0)
    alpha = np.clip((radial + star_h + star_v + diag1 + diag2) * border, 0.0, 1.0)
    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("vfx_flash_core.png", rgb, alpha)


def make_sparks_shard() -> Path:
    # 256x256 elongated diamond shard for velocity-aligned sparks
    size = 256
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (x / (size - 1)) * 2.0 - 1.0
    ny = (y / (size - 1)) * 2.0 - 1.0
    dist = np.abs(nx) * 2.4 + np.abs(ny) * 0.95
    core = np.exp(-(dist ** 2) / 0.18)
    halo = 0.50 * np.exp(-(nx ** 2 / 0.08 + ny ** 2 / 0.25))
    edge = np.clip(1.0 - np.maximum(np.abs(nx), np.abs(ny)) ** 6.0, 0.0, 1.0)
    alpha = np.clip((core + halo) * edge, 0.0, 1.0)
    rgb = np.ones((size, size, 3), dtype=np.float32)
    return save_rgba("vfx_sparks_shard.png", rgb, alpha)


def make_flipbook_burst_4x4() -> Path:
    # 1024x1024 (4x4 grid of 256x256 frames): energetic radial burst -> jagged expansion -> dissipating shards
    sheet = 1024
    cell = 256
    alpha_full = np.zeros((sheet, sheet), dtype=np.float32)
    y, x = np.mgrid[0:cell, 0:cell].astype(np.float32)
    nx = (x / (cell - 1)) * 2.0 - 1.0
    ny = (y / (cell - 1)) * 2.0 - 1.0
    r = np.sqrt(nx ** 2 + ny ** 2)
    theta = np.arctan2(ny, nx)
    box_guard = np.clip(1.0 - (np.maximum(np.abs(nx), np.abs(ny)) / 0.92) ** 8.0, 0.0, 1.0)

    noise_a = fbm_noise(cell, cell, seed=501, octaves=4)
    noise_b = fbm_noise(cell, cell, seed=502, octaves=4)

    for idx in range(16):
        row, col = divmod(idx, 4)
        t = idx / 15.0  # 0..1
        # Expanding ring + turbulent plasma rays
        radius_target = 0.14 + 0.64 * (t ** 0.72)
        thickness = 0.16 * (1.0 - 0.55 * t) + 0.05
        rays = 0.5 + 0.5 * np.sin(theta * 7.0 + t * 2.4 + (noise_a - 0.5) * 4.2)
        swirl = noise_a * (1.0 - t) + noise_b * t
        ring = np.exp(-(((r - radius_target - 0.14 * (swirl - 0.5)) / thickness) ** 2))
        inner_burst = (1.0 - t) ** 1.8 * np.exp(-(r ** 2) / (0.04 + 0.16 * t))
        shards = np.clip((rays * swirl) * 1.4 - 0.32, 0.0, 1.0) * np.exp(-((r - radius_target * 0.95) ** 2) / 0.14)

        fade_in = min(1.0, (idx + 1) / 2.0)
        fade_out = (1.0 - t) ** 0.85
        frame_alpha = np.clip((ring * 0.95 + inner_burst + shards * 0.85) * fade_in * fade_out * box_guard, 0.0, 1.0)
        alpha_full[row * cell : (row + 1) * cell, col * cell : (col + 1) * cell] = frame_alpha

    rgb = np.ones((sheet, sheet, 3), dtype=np.float32)
    return save_rgba("vfx_flipbook_burst_4x4.png", rgb, alpha_full)


def make_flipbook_darksmoke_4x4() -> Path:
    # 1024x1024 (4x4 grid of 256x256 frames): expanding dark smoke puff -> curling wisps -> fade out
    sheet = 1024
    cell = 256
    alpha_full = np.zeros((sheet, sheet), dtype=np.float32)
    rgb_val = np.ones((sheet, sheet), dtype=np.float32) * 0.85
    y, x = np.mgrid[0:cell, 0:cell].astype(np.float32)
    nx = (x / (cell - 1)) * 2.0 - 1.0
    ny = (y / (cell - 1)) * 2.0 - 1.0
    r = np.sqrt(nx ** 2 + ny ** 2)
    box_guard = np.clip(1.0 - (np.maximum(np.abs(nx), np.abs(ny)) / 0.90) ** 8.0, 0.0, 1.0)

    n1 = fbm_noise(cell, cell, seed=601, octaves=5)
    n2 = fbm_noise(cell, cell, seed=602, octaves=4)

    for idx in range(16):
        row, col = divmod(idx, 4)
        t = idx / 15.0
        scale_r = 0.28 + 0.56 * (t ** 0.65)
        billow = n1 * (1.0 - 0.6 * t) + n2 * (0.6 * t)
        density = np.clip((billow * 1.55 - 0.25 - 0.35 * t), 0.0, 1.0)
        envelope = np.exp(-((r / scale_r) ** 2) * 1.35)
        hollow = 1.0 - 0.55 * (t ** 1.1) * np.exp(-(r ** 2) / (0.04 + 0.12 * t))
        fade = (min(1.0, (idx + 1) / 2.5)) * ((1.0 - t) ** 0.78)
        frame_alpha = np.clip(density * envelope * hollow * fade * box_guard * 1.25, 0.0, 1.0)
        alpha_full[row * cell : (row + 1) * cell, col * cell : (col + 1) * cell] = frame_alpha
        rgb_val[row * cell : (row + 1) * cell, col * cell : (col + 1) * cell] = 0.75 + 0.25 * billow

    rgb = np.stack([rgb_val, rgb_val, rgb_val], axis=-1)
    return save_rgba("vfx_flipbook_darksmoke_4x4.png", rgb, alpha_full)


def main() -> None:
    generated = [
        make_claw_beam_energy(),
        make_claw_trail_slash(),
        make_dark_smoke_trail(),
        make_flash_core(),
        make_sparks_shard(),
        make_flipbook_burst_4x4(),
        make_flipbook_darksmoke_4x4(),
    ]
    for path in generated:
        print(f"Generated: {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
