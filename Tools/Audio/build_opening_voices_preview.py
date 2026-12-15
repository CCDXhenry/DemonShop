"""Generate ancient, weathered demon-voice preview WAVs for OpeningVoice1, OpeningVoice2, and FinaleVoice."""
from __future__ import annotations

import asyncio
from dataclasses import dataclass
from pathlib import Path
import subprocess
import tempfile
import wave

import edge_tts
import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

SAMPLE_RATE = 44100
OUT_DIR = Path("Assets/Sounds/Opening/Preview")
VOICE_NAME = "en-US-RogerNeural"


@dataclass(frozen=True)
class VoiceSpec:
    filename: str
    text: str
    rate: str
    pitch: str
    reverb_tail_s: float
    fade_out_s: float
    max_total_s: float | None
    seed: int


SPECS: list[VoiceSpec] = [
    VoiceSpec(
        filename="OpeningVoice1_preview.wav",
        text="Take your time working for me...",
        rate="-22%",
        pitch="-16Hz",
        reverb_tail_s=1.20,
        fade_out_s=0.22,
        max_total_s=None,
        seed=5101,
    ),
    VoiceSpec(
        filename="OpeningVoice2_preview.wav",
        text="until you find your soul.",
        rate="-22%",
        pitch="-16Hz",
        reverb_tail_s=1.20,
        fade_out_s=0.22,
        max_total_s=None,
        seed=5102,
    ),
    VoiceSpec(
        filename="FinaleVoice_preview.wav",
        text="No! That's mine!",
        rate="-8%",
        pitch="-18Hz",
        reverb_tail_s=0.35,
        fade_out_s=0.10,
        max_total_s=1.66,
        seed=5103,
    ),
]


def _butter_filter(
    signal: np.ndarray,
    low_hz: float | None,
    high_hz: float | None,
    order: int = 3,
) -> np.ndarray:
    nyquist = SAMPLE_RATE * 0.5
    if low_hz is None and high_hz is not None:
        sos = butter(order, min(high_hz / nyquist, 0.99), btype="lowpass", output="sos")
    elif low_hz is not None and high_hz is not None:
        sos = butter(
            order,
            [max(low_hz / nyquist, 1e-4), min(high_hz / nyquist, 0.99)],
            btype="bandpass",
            output="sos",
        )
    else:
        return signal
    return sosfilt(sos, signal)


def _trim_silence(samples: np.ndarray, pad_head_s: float = 0.020, pad_tail_s: float = 0.025) -> np.ndarray:
    peak = float(np.max(np.abs(samples)))
    if peak <= 1e-9:
        return samples
    thresh = peak * (10.0 ** (-42.0 / 20.0))
    hits = np.flatnonzero(np.abs(samples) >= thresh)
    if hits.size == 0:
        return samples
    start = max(0, int(hits[0]) - int(pad_head_s * SAMPLE_RATE))
    end = min(len(samples), int(hits[-1]) + int(pad_tail_s * SAMPLE_RATE))
    return samples[start:end]


def _decode_pcm_f32(path: Path) -> np.ndarray:
    raw = subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-i",
            str(path),
            "-f",
            "f32le",
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE),
            "-",
        ]
    )
    return np.frombuffer(raw, dtype=np.float32).astype(np.float64)


def _process_ffmpeg_chain(in_path: Path, out_wav: Path, extra_atempo: float = 1.0) -> np.ndarray:
    # Deeper vocal tract & formant drop (0.76x) + old weathered EQ shaping
    total_atempo = 1.31579 * extra_atempo
    af = (
        f"asetrate={SAMPLE_RATE}*0.76,"
        f"aresample={SAMPLE_RATE},"
        f"atempo={total_atempo:.5f},"
        "highpass=f=42,"
        "bass=g=5:f=125,"
        "equalizer=f=380:width_type=q:width=1.2:g=-2.5,"
        "equalizer=f=2200:width_type=q:width=1.4:g=2.0,"
        "treble=g=-4:f=4200,"
        "lowpass=f=5800"
    )
    subprocess.check_call(
        [
            "ffmpeg",
            "-v",
            "error",
            "-y",
            "-i",
            str(in_path),
            "-af",
            af,
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE),
            "-c:a",
            "pcm_f32le",
            str(out_wav),
        ]
    )
    return _decode_pcm_f32(out_wav)


def _build_diffused_ir(seed: int, tail_s: float) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = max(1, int(round(tail_s * SAMPLE_RATE)))
    t = np.arange(n, dtype=np.float64) / SAMPLE_RATE
    tau = max(0.08, tail_s / 3.0)
    ir = rng.normal(size=n) * np.exp(-t / tau)
    ramp_n = min(n, int(0.008 * SAMPLE_RATE))
    if ramp_n > 0:
        ir[:ramp_n] *= np.linspace(0.0, 1.0, ramp_n)
    # Dark cavern stone damping at 2000 Hz
    ir = _butter_filter(ir, None, 2000.0, order=2)
    ir_energy = float(np.sqrt(np.sum(np.square(ir))))
    return ir / max(ir_energy, 1e-9)


def _apply_ancient_demon_fx(dry: np.ndarray, spec: VoiceSpec) -> np.ndarray:
    rng = np.random.default_rng(spec.seed + 77)
    n_dry = len(dry)

    # Short-time vocal envelope (~15 ms window) to couple rasp & breath naturally
    win = max(1, int(round(0.015 * SAMPLE_RATE)))
    env = np.sqrt(np.convolve(np.square(dry), np.ones(win) / win, mode="same"))
    env_peak = float(np.max(env))
    env_norm = env / max(env_peak, 1e-9)

    # 1a. Vocal gravel / aging fold flutter: narrow 26-36 Hz modulation (~12% depth)
    flutter_raw = _butter_filter(rng.normal(size=n_dry), 26.0, 36.0, order=2)
    flutter_rms = float(np.sqrt(np.mean(np.square(flutter_raw))))
    flutter = flutter_raw / max(flutter_rms, 1e-9)
    modulated_dry = dry * (1.0 + 0.12 * np.clip(flutter, -2.5, 2.5))

    # 1b. Soft-saturated 900-3200 Hz throat rasp grit (+0.18)
    mid_grit_src = _butter_filter(modulated_dry, 900.0, 3200.0, order=2)
    mid_rms = float(np.sqrt(np.mean(np.square(mid_grit_src))))
    if mid_rms > 1e-9:
        rasp_grit = np.tanh((mid_grit_src / mid_rms) * 1.45) * mid_rms
    else:
        rasp_grit = mid_grit_src

    # 1c. Subtle weathered breath texture coupled to voice envelope (1600-4200 Hz, +0.045)
    breath_noise = _butter_filter(rng.normal(size=n_dry), 1600.0, 4200.0, order=2)
    breath_rms = float(np.sqrt(np.mean(np.square(breath_noise))))
    breath_layer = (breath_noise / max(breath_rms, 1e-9)) * env_norm * (float(np.sqrt(np.mean(np.square(dry)))) * 0.45)

    weathered_dry = modulated_dry + 0.18 * rasp_grit + 0.045 * breath_layer

    # Pad for reverb & echo tail
    tail_samples = int(round(spec.reverb_tail_s * SAMPLE_RATE))
    padded = np.zeros(n_dry + tail_samples, dtype=np.float64)
    padded[:n_dry] = weathered_dry

    # 2. Ancient chest sub-resonance (soft-saturated -> LP 240 Hz + 14ms micro-delay, +0.24)
    dry_rms = float(np.sqrt(np.mean(np.square(weathered_dry))))
    sat_full = np.tanh((padded / max(dry_rms, 1e-9)) * 1.25) * max(dry_rms, 1e-9)
    chest_src = _butter_filter(sat_full, None, 240.0, order=3)
    chest = np.zeros_like(padded)
    delay_14ms = int(round(0.014 * SAMPLE_RATE))
    if delay_14ms < len(padded):
        chest[delay_14ms:] = chest_src[:-delay_14ms]

    # 3. Ancient stone cavern diffused reverb (~ -12 dB wet)
    ir = _build_diffused_ir(spec.seed, spec.reverb_tail_s)
    reverb_full = fftconvolve(weathered_dry, ir, mode="full")
    reverb = np.zeros_like(padded)
    n_rev = min(len(padded), len(reverb_full))
    reverb[:n_rev] = reverb_full[:n_rev]

    # 4. 235ms warm ancient low-passed echo (LP 2000 Hz, +0.15)
    echo_src = _butter_filter(padded, None, 2000.0, order=2)
    echo = np.zeros_like(padded)
    delay_235ms = int(round(0.235 * SAMPLE_RATE))
    if delay_235ms < len(padded):
        echo[delay_235ms:] = echo_src[:-delay_235ms]

    mixed = padded + 0.24 * chest + 0.25 * reverb + 0.15 * echo

    # Trim trailing dead air below -56 dBFS while preserving decay tail
    peak_mix = float(np.max(np.abs(mixed)))
    if peak_mix > 1e-9:
        tail_thresh = peak_mix * (10.0 ** (-56.0 / 20.0))
        active = np.flatnonzero(np.abs(mixed) >= tail_thresh)
        if active.size > 0:
            min_end = min(len(mixed), n_dry + int(round(0.18 * SAMPLE_RATE)))
            end = min(len(mixed), max(min_end, int(active[-1]) + int(round(0.06 * SAMPLE_RATE))))
            mixed = mixed[:end]

    if spec.max_total_s is not None:
        max_len = int(round(spec.max_total_s * SAMPLE_RATE))
        if len(mixed) > max_len:
            mixed = mixed[:max_len]

    # Smooth 5ms cosine fade-in and tail cosine fade-out to zero
    n = len(mixed)
    fade_in_n = min(n // 4, int(round(0.005 * SAMPLE_RATE)))
    if fade_in_n > 1:
        u = np.linspace(0.0, 1.0, fade_in_n)
        mixed[:fade_in_n] *= 0.5 * (1.0 - np.cos(np.pi * u))

    fade_out_n = min(n // 2, int(round(spec.fade_out_s * SAMPLE_RATE)))
    if fade_out_n > 1:
        u = np.linspace(1.0, 0.0, fade_out_n)
        mixed[-fade_out_n:] *= 0.5 * (1.0 - np.cos(np.pi * u))

    mixed -= np.mean(mixed)
    if fade_in_n > 1:
        mixed[:fade_in_n] *= np.linspace(0.0, 1.0, fade_in_n)
    if fade_out_n > 1:
        mixed[-fade_out_n:] *= np.linspace(1.0, 0.0, fade_out_n)

    peak = float(np.max(np.abs(mixed)))
    assert peak > 0.0 and np.isfinite(mixed).all()
    target_peak = 10.0 ** (-1.5 / 20.0)
    return mixed * (target_peak / peak)


def _write_pcm16_wav(path: Path, samples: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = np.clip(np.round(samples * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())


async def _synthesize_tts(spec: VoiceSpec, mp3_path: Path) -> None:
    comm = edge_tts.Communicate(spec.text, VOICE_NAME, rate=spec.rate, pitch=spec.pitch)
    await comm.save(str(mp3_path))


async def generate_all() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        for spec in SPECS:
            raw_mp3 = tmp_dir / f"{spec.filename}.mp3"
            fx_wav = tmp_dir / f"{spec.filename}.fx.wav"
            await _synthesize_tts(spec, raw_mp3)

            processed = _process_ffmpeg_chain(raw_mp3, fx_wav, extra_atempo=1.0)
            dry = _trim_silence(processed)

            if spec.max_total_s is not None:
                budget_dry_s = max(0.85, spec.max_total_s - spec.reverb_tail_s * 0.72)
                dry_s = len(dry) / SAMPLE_RATE
                if dry_s > budget_dry_s:
                    extra_atempo = min(1.22, dry_s / budget_dry_s)
                    processed = _process_ffmpeg_chain(raw_mp3, fx_wav, extra_atempo=extra_atempo)
                    dry = _trim_silence(processed)

            final_samples = _apply_ancient_demon_fx(dry, spec)
            out_path = OUT_DIR / spec.filename
            _write_pcm16_wav(out_path, final_samples)
            print(
                f"Generated {out_path} ({len(final_samples) / SAMPLE_RATE:.3f}s, "
                f"dry={len(dry) / SAMPLE_RATE:.3f}s)"
            )


def main() -> None:
    asyncio.run(generate_all())


if __name__ == "__main__":
    main()
