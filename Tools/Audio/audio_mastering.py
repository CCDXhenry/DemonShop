"""FFmpeg-based audio cleanup, smart event extraction, seamless looping, and -3 dBFS WAV mastering."""
from __future__ import annotations

import hashlib
import math
from pathlib import Path
import shutil
import subprocess
import tempfile
import wave

import numpy as np

TARGET_SAMPLE_RATE = 44100
TARGET_PEAK_INT16 = 23197  # ~ -3.0 dBFS, matches Tools/Audio/commercial_sfx.py
FALLBACK_FFMPEG = Path(r"C:\Users\herong\Apps\ffmpeg\bin\ffmpeg.exe")

CRISP_CATEGORIES = {"egg", "monster_b"}
WARM_CATEGORIES = {"ambience", "bgm", "fog", "monster_a", "monster_c", "transition"}

TONE_PRESETS: dict[str, dict[str, int]] = {
    "kid_warm": {"ritual": 6500, "crisp": 13500, "warm": 8500, "default": 10000},
    "dark_realistic": {"ritual": 11500, "crisp": 14500, "warm": 11500, "default": 12500},
    "arcade_bright": {"ritual": 14000, "crisp": 16000, "warm": 14500, "default": 15000},
}


def find_ffmpeg() -> str:
    """Locate ffmpeg executable on PATH or known Windows installation path."""
    found = shutil.which("ffmpeg")
    if found:
        return found
    if FALLBACK_FFMPEG.is_file():
        return str(FALLBACK_FFMPEG)
    raise FileNotFoundError(
        "未找到 ffmpeg。请安装 ffmpeg 并加入 PATH，或放置于 C:\\Users\\herong\\Apps\\ffmpeg\\bin\\ffmpeg.exe"
    )


def _read_pcm16_wav(path: Path) -> tuple[np.ndarray, int, int]:
    with wave.open(str(path), "rb") as wf:
        channels = wf.getnchannels()
        sampwidth = wf.getsampwidth()
        sr = wf.getframerate()
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)
    if sampwidth != 2:
        raise ValueError(f"Expected 16-bit PCM WAV from ffmpeg, got {sampwidth * 8}-bit")
    samples = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    if channels > 1:
        samples = samples.reshape(-1, channels)
    else:
        samples = samples.reshape(-1, 1)
    return samples, sr, channels


def _write_pcm16_wav(path: Path, samples: np.ndarray, sample_rate: int) -> None:
    peak = float(np.max(np.abs(samples)))
    if not np.isfinite(peak) or peak == 0.0:
        raise ValueError("Silent or invalid signal during mastering")
    pcm = np.rint(samples / peak * TARGET_PEAK_INT16).astype("<i2")
    channels = samples.shape[1] if samples.ndim == 2 else 1
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setparams((channels, 2, sample_rate, 0, "NONE", "not compressed"))
        wf.writeframes(pcm.tobytes())


def _compute_raw_stats(samples: np.ndarray) -> dict[str, float]:
    """Measure pre-filter raw peak, RMS, crest factor, and clipping ratio."""
    if len(samples) == 0:
        return {"rawPeak": 0.0, "rawRms": 0.0, "rawCrestDb": 0.0, "rawClipRatio": 0.0}
    mono = np.mean(samples, axis=1)
    raw_peak = float(np.max(np.abs(samples)))
    raw_rms = float(np.sqrt(np.mean(np.square(mono))))
    raw_crest_db = 20.0 * math.log10(max(raw_peak, 1e-12) / max(raw_rms, 1e-12))
    raw_clip_ratio = float(np.mean(np.abs(samples) >= 0.99))
    return {
        "rawPeak": round(raw_peak, 5),
        "rawRms": round(raw_rms, 5),
        "rawCrestDb": round(raw_crest_db, 2),
        "rawClipRatio": round(raw_clip_ratio, 6),
    }


def _crossfade_concat(a: np.ndarray, b: np.ndarray, xfade: int) -> np.ndarray:
    """Concatenate two (N, C) arrays with equal-power cosine/sine crossfade over xfade samples."""
    if xfade <= 0 or len(a) <= xfade or len(b) <= xfade:
        return np.vstack([a, b])
    theta = np.linspace(0.0, math.pi * 0.5, xfade, endpoint=False)[:, None]
    fade_out = np.cos(theta)
    fade_in = np.sin(theta)
    middle = a[-xfade:] * fade_out + b[:xfade] * fade_in
    return np.vstack([a[:-xfade], middle, b[xfade:]])


def _select_steady_loop_slice(samples: np.ndarray, target_len: int, xfade: int, sr: int) -> np.ndarray:
    """Pick the most balanced steady segment when source exceeds target_len + xfade."""
    needed = target_len + xfade
    if len(samples) <= needed:
        return samples

    mono = np.mean(samples, axis=1)
    step = max(1, int(0.15 * sr))
    edge_frac = 0.25 if target_len <= int(4.0 * sr) else 0.10
    edge_len = max(1, int(target_len * edge_frac))

    candidates: list[tuple[float, float, int]] = []
    for start in range(0, len(samples) - needed + 1, step):
        win = mono[start : start + target_len]
        rms = float(np.sqrt(np.mean(np.square(win))))
        head_rms = float(np.sqrt(np.mean(np.square(win[:edge_len]))))
        tail_rms = float(np.sqrt(np.mean(np.square(win[-edge_len:]))))
        diff_db = abs(
            20.0 * math.log10(max(head_rms, 1e-12)) - 20.0 * math.log10(max(tail_rms, 1e-12))
        )
        candidates.append((rms, diff_db, start))

    max_rms = max(c[0] for c in candidates)
    strong = [c for c in candidates if c[0] >= 0.5 * max_rms] or candidates
    _, _, best_start = min(strong, key=lambda c: (c[1], -c[0]))
    return samples[best_start : best_start + needed]


def _build_seamless_loop(samples: np.ndarray, target_len: int, sr: int) -> np.ndarray:
    """Create an exact-length seamless loop with equal-power wrap crossfade."""
    n = len(samples)
    if n < 32:
        raise ValueError("Source audio too short to build seamless loop")

    xfade = min(int(1.2 * sr), max(16, n // 4), max(16, target_len // 4))
    xfade = max(xfade, min(int(0.05 * sr), n // 3, target_len // 3))

    source = _select_steady_loop_slice(samples, target_len, xfade, sr)
    needed = target_len + xfade
    tiled = source.copy()
    while len(tiled) < needed:
        tiled = _crossfade_concat(tiled, source, xfade)

    body = tiled[:target_len].copy()
    tail_overlap = tiled[target_len : target_len + xfade]

    theta = np.linspace(0.0, math.pi * 0.5, xfade, endpoint=False)[:, None]
    fade_in = np.sin(theta)
    fade_out = np.cos(theta)
    body[:xfade] = body[:xfade] * fade_in + tail_overlap * fade_out

    seam = min(len(body) // 4, max(8, sr // 500))
    ramp = np.linspace(0.0, 1.0, seam)[:, None]
    blend = 0.5 - 0.5 * np.cos(math.pi * ramp)
    join = 0.5 * (body[0:1] + body[-1:])
    body[:seam] = blend * body[:seam] + (1.0 - blend) * join
    body[-seam:] = blend[::-1] * body[-seam:] + (1.0 - blend[::-1]) * join
    return body


def _find_event_start(samples: np.ndarray, target_len: int, sr: int) -> int:
    """Locate the primary acoustic event onset inside a longer raw clip."""
    n = len(samples)
    if n <= target_len:
        return 0

    mono = np.mean(samples, axis=1)
    win = max(16, int(0.020 * sr))
    hop = max(8, int(0.005 * sr))
    if n < win:
        return 0

    n_frames = (n - win) // hop + 1
    idx = np.arange(win)[None, :] + np.arange(n_frames)[:, None] * hop
    frames = mono[idx]
    win_rms = np.sqrt(np.mean(np.square(frames), axis=1))
    peak_rms = float(np.max(win_rms))
    if peak_rms <= 0.0:
        return 0

    strong_frames = np.flatnonzero(win_rms >= 0.35 * peak_rms)
    anchor_idx = int(strong_frames[0]) if strong_frames.size > 0 else int(np.argmax(win_rms))

    # Walk backward up to 80ms to include softer attack buildup leading into the main event.
    max_back_frames = max(1, int(0.080 / (hop / sr)))
    steps = 0
    while anchor_idx > 0 and steps < max_back_frames and win_rms[anchor_idx - 1] > 0.08 * peak_rms:
        anchor_idx -= 1
        steps += 1

    preroll = int(0.015 * sr)
    start_sample = max(0, anchor_idx * hop - preroll)
    max_start = n - target_len
    return min(start_sample, max_start)


def _frame_oneshot(samples: np.ndarray, target_len: int, sr: int) -> np.ndarray:
    """Extract main event window (or zero-pad) to exact target_len with smooth cosine fades."""
    channels = samples.shape[1]
    if len(samples) > target_len:
        start = _find_event_start(samples, target_len, sr)
        out = samples[start : start + target_len].copy()
    elif len(samples) == target_len:
        out = samples.copy()
    else:
        pad = np.zeros((target_len - len(samples), channels), dtype=np.float64)
        out = np.vstack([samples, pad])

    fade_in_len = min(len(out) // 4, max(8, int(0.003 * sr)))
    fade_out_len = min(len(out) // 3, max(16, int(0.035 * sr)))

    in_curve = (0.5 - 0.5 * np.cos(np.pi * np.linspace(0.0, 1.0, fade_in_len)))[:, None]
    out_curve = (0.5 + 0.5 * np.cos(np.pi * np.linspace(0.0, 1.0, fade_out_len)))[:, None]
    out[:fade_in_len] *= in_curve
    out[-fade_out_len:] *= out_curve
    out[0] = 0.0
    out[-1] = 0.0
    return out


def _lowpass_cutoff(category: str, tone_preset: str = "kid_warm") -> int:
    if tone_preset not in TONE_PRESETS:
        raise ValueError(
            f"Unsupported tone_preset '{tone_preset}'. Valid presets: {sorted(TONE_PRESETS)}"
        )
    table = TONE_PRESETS[tone_preset]
    if category == "ritual":
        return table["ritual"]
    if category in CRISP_CATEGORIES:
        return table["crisp"]
    if category in WARM_CATEGORIES:
        return table["warm"]
    return table["default"]


def master_audio(
    src_path: Path,
    dst_path: Path,
    *,
    target_duration: float,
    channels: int = 1,
    loop: bool = False,
    category: str = "sfx",
    denoise: bool = False,
    tone_preset: str = "kid_warm",
) -> dict:
    """Clean, tone-shape, extract/loop, and peak-normalize audio into 44.1 kHz PCM16 WAV."""
    if channels not in (1, 2):
        raise ValueError(f"Unsupported channel count: {channels}")
    ffmpeg_bin = find_ffmpeg()
    src_bytes = src_path.read_bytes()
    raw_sha256 = hashlib.sha256(src_bytes).hexdigest()

    cutoff_hz = _lowpass_cutoff(category, tone_preset=tone_preset)
    filters = ["highpass=f=30"]
    if denoise:
        nr = 6 if category in {"ambience", "bgm"} else 8
        filters.append(f"afftdn=nr={nr}:nf=-36:tn=1")
    filters.append(f"lowpass=f={cutoff_hz}")

    with tempfile.TemporaryDirectory() as tmp:
        raw_decoded_path = Path(tmp) / "raw_decoded.wav"
        subprocess.run(
            [
                ffmpeg_bin,
                "-y",
                "-nostdin",
                "-loglevel",
                "error",
                "-i",
                str(src_path),
                "-ar",
                str(TARGET_SAMPLE_RATE),
                "-ac",
                str(channels),
                "-sample_fmt",
                "s16",
                str(raw_decoded_path),
            ],
            check=True,
        )
        raw_samples, _, _ = _read_pcm16_wav(raw_decoded_path)
        raw_stats = _compute_raw_stats(raw_samples)

        cleaned_path = Path(tmp) / "cleaned.wav"
        subprocess.run(
            [
                ffmpeg_bin,
                "-y",
                "-nostdin",
                "-loglevel",
                "error",
                "-i",
                str(src_path),
                "-af",
                ",".join(filters),
                "-ar",
                str(TARGET_SAMPLE_RATE),
                "-ac",
                str(channels),
                "-sample_fmt",
                "s16",
                str(cleaned_path),
            ],
            check=True,
        )
        samples, sr, ch = _read_pcm16_wav(cleaned_path)

    if len(samples) == 0 or float(np.max(np.abs(samples))) == 0.0:
        raise ValueError("Cleaned audio signal is empty or silent")

    samples = samples - np.mean(samples, axis=0, keepdims=True)
    target_len = max(1, round(TARGET_SAMPLE_RATE * target_duration))

    if loop:
        framed = _build_seamless_loop(samples, target_len, sr)
    else:
        framed = _frame_oneshot(samples, target_len, sr)

    _write_pcm16_wav(dst_path, framed, sr)
    master_bytes = dst_path.read_bytes()
    master_sha256 = hashlib.sha256(master_bytes).hexdigest()

    return {
        "rawSha256": raw_sha256,
        "masterSha256": master_sha256,
        "sampleRate": sr,
        "channels": ch,
        "seconds": round(len(framed) / sr, 4),
        "peakDbfs": round(20.0 * math.log10(TARGET_PEAK_INT16 / 32768.0), 2),
        "lowpassHz": cutoff_hz,
        "tonePreset": tone_preset,
        "denoised": denoise,
        "loop": loop,
        "rawStats": raw_stats,
    }
