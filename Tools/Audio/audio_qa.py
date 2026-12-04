"""Offline acoustic QA gate to reject buzz, white noise, clipping, dead air, and broken loops."""
from __future__ import annotations

from dataclasses import asdict, dataclass
import math
from pathlib import Path

import numpy as np
from scipy.signal import stft

TARGET_SAMPLE_RATE = 44100

QA_HF_LIMITS: dict[str, dict[str, float]] = {
    "kid_warm": {"egg": 0.55, "broadband": 0.35, "other": 0.45},
    "dark_realistic": {"egg": 0.55, "broadband": 0.40, "other": 0.50},
    "arcade_bright": {"egg": 0.60, "broadband": 0.45, "other": 0.55},
}


@dataclass(frozen=True)
class QAResult:
    passed: bool
    reasons: list[str]
    metrics: dict[str, float]

    def to_dict(self) -> dict:
        return asdict(self)


def read_wav_float(path: Path) -> tuple[np.ndarray, int, int]:
    """Read a PCM WAV file into float32 samples shaped (n_samples, channels) in [-1, 1]."""
    import wave

    with wave.open(str(path), "rb") as wf:
        channels = wf.getnchannels()
        sampwidth = wf.getsampwidth()
        sr = wf.getframerate()
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)

    if sampwidth == 2:
        data = np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768.0
    elif sampwidth == 4:
        data = np.frombuffer(raw, dtype="<i4").astype(np.float32) / 2147483648.0
    elif sampwidth == 1:
        data = (np.frombuffer(raw, dtype=np.uint8).astype(np.float32) - 128.0) / 128.0
    else:
        raise ValueError(f"Unsupported WAV sample width: {sampwidth} bytes")

    if channels > 1:
        data = data.reshape(-1, channels)
    else:
        data = data.reshape(-1, 1)
    return data, sr, channels


def _dbfs(linear: float) -> float:
    return 20.0 * math.log10(max(float(linear), 1e-12))


def evaluate_audio(
    path: Path,
    *,
    target_duration: float,
    loop: bool,
    category: str = "sfx",
    expected_channels: int | None = None,
    raw_stats: dict | None = None,
    tone_preset: str = "kid_warm",
) -> QAResult:
    """Evaluate a mastered WAV against format, energy, crest-factor, anti-noise, onset, and loop rules."""
    if tone_preset not in QA_HF_LIMITS:
        raise ValueError(
            f"Unsupported tone_preset '{tone_preset}'. Valid presets: {sorted(QA_HF_LIMITS)}"
        )
    reasons: list[str] = []
    data, sr, channels = read_wav_float(path)
    n_samples = data.shape[0]

    if n_samples == 0 or not np.all(np.isfinite(data)):
        return QAResult(
            passed=False,
            reasons=["Empty or non-finite audio signal"],
            metrics={"sampleRate": float(sr), "channels": float(channels)},
        )

    if sr != TARGET_SAMPLE_RATE:
        reasons.append(f"Sample rate {sr} != {TARGET_SAMPLE_RATE}")
    if expected_channels is not None and channels != expected_channels:
        reasons.append(f"Channel count {channels} != {expected_channels}")

    actual_duration = n_samples / sr
    if abs(actual_duration - target_duration) > 0.06:
        reasons.append(
            f"Duration mismatch: actual {actual_duration:.3f}s vs target {target_duration:.3f}s"
        )

    if raw_stats is not None:
        raw_clip = float(raw_stats.get("rawClipRatio", 0.0))
        raw_peak = float(raw_stats.get("rawPeak", 0.0))
        raw_crest = float(raw_stats.get("rawCrestDb", 99.0))
        if raw_clip >= 0.005:
            reasons.append(
                f"Raw pre-mastering clipping detected ({raw_clip * 100:.2f}% samples >= 0.99)"
            )
        if raw_peak >= 0.99 and raw_crest < 5.0:
            reasons.append(
                f"Raw signal saturated/distorted (peak={raw_peak:.3f}, crest={raw_crest:.1f} dB < 5.0 dB)"
            )

    mono = np.mean(data, axis=1)
    peak = float(np.max(np.abs(data)))
    rms = float(np.sqrt(np.mean(np.square(mono))))
    peak_dbfs = _dbfs(peak)
    rms_dbfs = _dbfs(rms)
    crest_db = peak_dbfs - rms_dbfs

    quiet_category = category in {"ambience", "bgm"}
    min_rms_dbfs = -48.0 if quiet_category else -45.0
    if rms_dbfs < min_rms_dbfs:
        reasons.append(f"Signal too quiet (RMS {rms_dbfs:.1f} dBFS < {min_rms_dbfs:.1f} dBFS)")
    if peak_dbfs < -18.0:
        reasons.append(f"Peak too low ({peak_dbfs:.1f} dBFS < -18.0 dBFS)")

    min_crest_db = 5.0 if loop else 6.0
    if crest_db < min_crest_db:
        reasons.append(
            f"Low crest factor / brick-wall buzz ({crest_db:.1f} dB < {min_crest_db:.1f} dB)"
        )

    clip_ratio = float(np.mean(np.abs(data) >= 0.995))
    if clip_ratio >= 0.001:
        reasons.append(f"Clipping detected ({clip_ratio * 100:.2f}% samples >= 0.995)")

    # Spectral flatness (Wiener entropy) and high-frequency energy ratio on active STFT frames
    nperseg = min(1024, max(64, n_samples // 2))
    freqs, _, zxx = stft(mono, fs=sr, nperseg=nperseg, noverlap=nperseg // 2)
    power = np.abs(zxx) ** 2 + 1e-18
    frame_energy = np.sum(power, axis=0)
    peak_frame = float(np.max(frame_energy))
    active_mask = frame_energy >= peak_frame * (10.0 ** (-25.0 / 10.0))
    if not np.any(active_mask):
        active_mask = np.ones_like(frame_energy, dtype=bool)

    active_power = power[:, active_mask]
    # Measure spectral flatness inside the 100 Hz - 9.5 kHz passband so intentional
    # mastering lowpass rolloff above 11.5 kHz does not mask broadband white noise.
    passband_mask = (freqs >= 100.0) & (freqs <= 9500.0)
    bins = active_power[passband_mask, :] if np.any(passband_mask) else active_power[1:, :]
    geom_mean = np.exp(np.mean(np.log(bins), axis=0))
    arith_mean = np.mean(bins, axis=0)
    flatness_frames = geom_mean / np.maximum(arith_mean, 1e-18)
    median_flatness = float(np.median(flatness_frames))

    hf_mask = freqs > 8000.0
    if np.any(hf_mask):
        hf_ratio = float(np.sum(active_power[hf_mask, :]) / np.maximum(np.sum(active_power), 1e-18))
    else:
        hf_ratio = 0.0

    is_broadband_texture = category in {"ambience", "fog"}
    max_flatness = 0.52 if is_broadband_texture else 0.45
    hf_limits = QA_HF_LIMITS[tone_preset]
    if category == "egg":
        max_hf_ratio = hf_limits["egg"]
    elif is_broadband_texture:
        max_hf_ratio = hf_limits["broadband"]
    else:
        max_hf_ratio = hf_limits["other"]

    if median_flatness > max_flatness:
        reasons.append(
            f"Noise-like spectrum (spectral flatness {median_flatness:.3f} > {max_flatness:.2f})"
        )
    if hf_ratio > max_hf_ratio:
        reasons.append(
            f"Excessive high-frequency hiss (>8 kHz ratio {hf_ratio:.3f} > {max_hf_ratio:.2f})"
        )

    onset_seconds = 0.0
    active_ratio = 1.0
    seam_delta_ratio = 0.0
    loop_energy_diff_db = 0.0

    if not loop:
        onset_thresh = 10.0 ** (-36.0 / 20.0)
        hits = np.flatnonzero(np.abs(mono) >= onset_thresh)
        if hits.size == 0:
            onset_seconds = actual_duration
            reasons.append("No sample exceeds -36 dBFS onset threshold")
        else:
            onset_seconds = float(hits[0] / sr)
            if onset_seconds > 0.15:
                reasons.append(f"Delayed onset ({onset_seconds:.3f}s > 0.150s)")

        active_frame_thresh = 10.0 ** (-45.0 / 20.0)
        hop = max(1, int(0.02 * sr))
        n_windows = max(1, n_samples // hop)
        trimmed = mono[: n_windows * hop].reshape(n_windows, hop)
        win_rms = np.sqrt(np.mean(np.square(trimmed), axis=1))
        active_ratio = float(np.mean(win_rms >= active_frame_thresh))
        if active_ratio < 0.12:
            reasons.append(f"Insufficient active signal ({active_ratio * 100:.1f}% < 12.0%)")
    else:
        seam_delta = float(abs(mono[0] - mono[-1]))
        seam_delta_ratio = seam_delta / max(peak, 1e-12)
        if seam_delta_ratio > 0.025:
            reasons.append(
                f"Loop seam discontinuity ({seam_delta_ratio:.4f} of peak > 0.0250)"
            )
        edge_frac = 0.25 if actual_duration <= 4.0 else 0.10
        edge_len = max(1, int(n_samples * edge_frac))
        head_rms = float(np.sqrt(np.mean(np.square(mono[:edge_len]))))
        tail_rms = float(np.sqrt(np.mean(np.square(mono[-edge_len:]))))
        loop_energy_diff_db = abs(_dbfs(head_rms) - _dbfs(tail_rms))
        if loop_energy_diff_db > 9.0:
            reasons.append(
                f"Loop head/tail energy imbalance ({loop_energy_diff_db:.1f} dB > 9.0 dB)"
            )

    metrics = {
        "sampleRate": float(sr),
        "channels": float(channels),
        "duration": round(actual_duration, 4),
        "peakDbfs": round(peak_dbfs, 2),
        "rmsDbfs": round(rms_dbfs, 2),
        "crestDb": round(crest_db, 2),
        "clipRatio": round(clip_ratio, 6),
        "spectralFlatness": round(median_flatness, 4),
        "hfEnergyRatio": round(hf_ratio, 4),
        "onsetSeconds": round(onset_seconds, 4),
        "activeRatio": round(active_ratio, 4),
        "seamDeltaRatio": round(seam_delta_ratio, 6),
        "loopEnergyDiffDb": round(loop_energy_diff_db, 2),
    }
    return QAResult(passed=not reasons, reasons=reasons, metrics=metrics)
