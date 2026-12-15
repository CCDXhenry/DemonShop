"""Synthesize a physical-acoustic preview of OpeningDollEscape inspired by plastic/hard-floor footsteps."""
from __future__ import annotations

from pathlib import Path
import wave

import numpy as np
from scipy.signal import butter, sosfilt

SAMPLE_RATE = 44100
DURATION_SEC = 3.10
OUT_PATH = Path("Assets/Sounds/Opening/Preview/OpeningDollEscape_preview.wav")


def _butter_band(
    signal: np.ndarray,
    low_hz: float | None,
    high_hz: float | None,
    order: int = 3,
) -> np.ndarray:
    """Apply a zero-safe Butterworth lowpass or bandpass filter at SAMPLE_RATE."""
    nyquist = SAMPLE_RATE * 0.5
    if low_hz is None and high_hz is not None:
        sos = butter(order, min(high_hz / nyquist, 0.99), btype="lowpass", output="sos")
    elif low_hz is not None and high_hz is not None:
        lo = max(low_hz / nyquist, 1e-4)
        hi = min(high_hz / nyquist, 0.99)
        sos = butter(order, [lo, hi], btype="bandpass", output="sos")
    else:
        return signal
    return sosfilt(sos, signal)


def _normalize_rms(signal: np.ndarray) -> np.ndarray:
    rms = float(np.sqrt(np.mean(np.square(signal))))
    return signal / max(rms, 1e-9)


def _damped_mode(t: np.ndarray, freq_hz: float, decay_s: float, attack_s: float) -> np.ndarray:
    env = np.exp(-t / decay_s) * (1.0 - np.exp(-t / attack_s))
    return np.sin(2.0 * np.pi * freq_hz * t) * env


def _build_single_step(
    rng: np.random.Generator,
    is_left: bool,
    force: float,
    brightness: float,
) -> np.ndarray:
    """Synthesize one plastic/hard-floor footstep (~180 ms buffer, ~110-140 ms active body)."""
    step_len = int(0.22 * SAMPLE_RATE)
    t = np.arange(step_len, dtype=np.float64) / SAMPLE_RATE

    # Slight left/right asymmetry (±7% pitch shift)
    pitch_scale = 1.0 + (0.045 if is_left else -0.045) + float(rng.uniform(-0.025, 0.025))

    # 1. Low-frequency landing thump (0-120 Hz, 25-35ms decay)
    thump_decay = float(rng.uniform(0.026, 0.034))
    thump_noise = _normalize_rms(_butter_band(rng.normal(size=step_len), None, 118.0 * pitch_scale, order=3))
    thump_env = np.exp(-t / thump_decay) * (1.0 - np.exp(-t / 0.0022))
    thump_modal = _damped_mode(t, 82.0 * pitch_scale, thump_decay * 0.85, 0.0025)
    layer_thump = (0.72 * thump_noise * thump_env + 0.28 * thump_modal) * 1.16

    # 2. Plastic/hard-ground body resonance (130-290 Hz + 2 inharmonic damped modes, 35-55ms decay)
    body_decay = float(rng.uniform(0.038, 0.052))
    body_noise = _normalize_rms(
        _butter_band(rng.normal(size=step_len), 128.0 * pitch_scale, 288.0 * pitch_scale, order=3)
    )
    body_env = np.exp(-t / body_decay) * (1.0 - np.exp(-t / 0.0018))
    mode_a = _damped_mode(t, 176.0 * pitch_scale, body_decay * 0.95, 0.0018)
    mode_b = _damped_mode(t, 241.0 * pitch_scale, body_decay * 0.72, 0.0022)
    layer_body = (0.76 * body_noise * body_env + 0.16 * mode_a + 0.08 * mode_b) * 1.06

    # 3. Sole hard slap thickness (320-680 Hz and 750-1450 Hz, 18-32ms decay)
    slap_low_decay = float(rng.uniform(0.020, 0.030))
    slap_low_noise = _normalize_rms(
        _butter_band(rng.normal(size=step_len), 320.0 * pitch_scale, 680.0 * pitch_scale, order=3)
    )
    slap_low_env = np.exp(-t / slap_low_decay) * (1.0 - np.exp(-t / 0.0012))

    slap_mid_decay = float(rng.uniform(0.018, 0.026))
    slap_mid_noise = _normalize_rms(
        _butter_band(rng.normal(size=step_len), 750.0 * pitch_scale, 1450.0 * pitch_scale, order=3)
    )
    slap_mid_env = np.exp(-t / slap_mid_decay) * (1.0 - np.exp(-t / 0.0010))
    layer_slap = 0.58 * slap_low_noise * slap_low_env + 0.62 * slap_mid_noise * slap_mid_env

    # 4. Forefoot roll & scuff texture delayed by 24-38ms (450-3200 Hz + light 3500-6000 Hz touch)
    delay_sec = float(rng.uniform(0.025, 0.036))
    delay_samples = int(delay_sec * SAMPLE_RATE)
    t_roll = np.maximum(t - delay_sec, 0.0)
    active_roll = (np.arange(step_len) >= delay_samples).astype(np.float64)

    roll_decay = float(rng.uniform(0.045, 0.062))
    roll_mid = _normalize_rms(
        _butter_band(rng.normal(size=step_len), 450.0 * pitch_scale, 2800.0, order=3)
    )
    roll_air = _normalize_rms(_butter_band(rng.normal(size=step_len), 3500.0, 5800.0, order=3))
    roll_env = active_roll * np.exp(-t_roll / roll_decay) * (1.0 - np.exp(-t_roll / 0.0045))
    layer_roll = (0.34 * roll_mid + 0.23 * roll_air * brightness) * roll_env

    # Gentle early air transient at strike
    tap_air = _normalize_rms(_butter_band(rng.normal(size=step_len), 3600.0, 5900.0, order=3))
    tap_env = np.exp(-t / 0.014) * (1.0 - np.exp(-t / 0.0008))
    layer_tap = 0.19 * brightness * tap_air * tap_env

    step = (layer_thump + layer_body + layer_slap + layer_roll + layer_tap) * force

    # Smooth tail edge inside the step buffer to avoid truncation clicks
    tail_fade = np.clip((step_len - np.arange(step_len)) / (0.025 * SAMPLE_RATE), 0.0, 1.0)
    step *= 0.5 * (1.0 - np.cos(np.pi * tail_fade))
    return step


def synthesize_opening_footsteps_preview() -> np.ndarray:
    """Build the 3.10s 12-step OpeningDollEscape preview waveform."""
    rng = np.random.default_rng(20261215)
    total_samples = round(DURATION_SEC * SAMPLE_RATE)
    track = np.zeros(total_samples, dtype=np.float64)

    # 12 steps starting at 0.03s, intervals ~0.22-0.26s (brisk start -> steady sprint -> fleeing away)
    base_intervals = [0.22, 0.22, 0.23, 0.24, 0.24, 0.24, 0.25, 0.25, 0.25, 0.26, 0.26]
    step_times: list[float] = [0.03]
    for dt in base_intervals:
        jitter = float(rng.uniform(-0.009, 0.009))
        step_times.append(step_times[-1] + dt + jitter)

    for idx, step_t in enumerate(step_times):
        # Distance attenuation after 1.65s as the doll runs away down the street
        if step_t <= 1.65:
            dist_gain = 1.0
            brightness = 1.0
        else:
            progress = np.clip((step_t - 1.65) / (2.75 - 1.65), 0.0, 1.0)
            dist_gain = float(1.0 - 0.62 * (progress ** 1.15))
            brightness = float(1.0 - 0.42 * progress)

        force = float(rng.uniform(0.88, 1.05)) * dist_gain
        step_wave = _build_single_step(
            rng=rng,
            is_left=(idx % 2 == 0),
            force=force,
            brightness=brightness,
        )
        start_idx = int(round(step_t * SAMPLE_RATE))
        end_idx = min(total_samples, start_idx + len(step_wave))
        if end_idx > start_idx:
            track[start_idx:end_idx] += step_wave[: end_idx - start_idx]

    # Subtle outdoor ground early reflections (18ms @ 0.10, 39ms @ 0.06)
    reflected = track.copy()
    for lag_s, gain in [(0.018, 0.10), (0.039, 0.06)]:
        lag = int(round(lag_s * SAMPLE_RATE))
        reflected[lag:] += gain * track[:-lag]

    # Full-track 4th-order 6200 Hz lowpass so >7 kHz energy stays near 0%
    filtered = _butter_band(reflected, None, 6200.0, order=4)

    # Smooth 5ms fade-in and 2.65s-3.10s cosine fade-out
    t = np.arange(total_samples, dtype=np.float64) / SAMPLE_RATE
    fade_in = np.clip(t / 0.005, 0.0, 1.0)
    fade_in = 0.5 * (1.0 - np.cos(np.pi * fade_in))

    fade_out_u = np.clip((DURATION_SEC - t) / (DURATION_SEC - 2.65), 0.0, 1.0)
    fade_out = 0.5 * (1.0 - np.cos(np.pi * fade_out_u))

    shaped = filtered * fade_in * fade_out
    shaped -= np.mean(shaped)

    # Peak normalize to -2.5 dBFS
    target_peak = 10.0 ** (-2.5 / 20.0)
    peak = float(np.max(np.abs(shaped)))
    assert peak > 0.0 and np.isfinite(shaped).all()
    normalized = shaped * (target_peak / peak)
    return normalized


def write_pcm16_wav(path: Path, samples: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.clip(np.round(samples * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())


def main() -> None:
    samples = synthesize_opening_footsteps_preview()
    write_pcm16_wav(OUT_PATH, samples)
    print(f"Generated {OUT_PATH} ({len(samples) / SAMPLE_RATE:.2f}s, {SAMPLE_RATE}Hz, mono)")


if __name__ == "__main__":
    main()
