"""Offline unit tests for catalog schema, acoustic QA, FFmpeg mastering, and AI retry pipeline."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import tempfile
import unittest
import wave

import numpy as np

from audio_mastering import master_audio
from audio_qa import TARGET_SAMPLE_RATE, evaluate_audio, read_wav_float
from commercial_sfx import verify_report
from generate_ai_sfx import (
    ExternalImportGenerator,
    PILOT_NAMES,
    RawAudioResult,
    load_catalog,
    main as generate_main,
    run_batch,
    select_specs,
)


def _write_wav(path: Path, samples: np.ndarray, sr: int = TARGET_SAMPLE_RATE) -> None:
    arr = np.asarray(samples, dtype=np.float64)
    if arr.ndim == 1:
        channels = 1
    else:
        channels = arr.shape[1]
    pcm = np.clip(np.rint(arr * 32767.0), -32768, 32767).astype("<i2")
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setparams((channels, 2, sr, 0, "NONE", "not compressed"))
        wf.writeframes(pcm.tobytes())


def _clean_oneshot(duration: float = 0.8, sr: int = TARGET_SAMPLE_RATE) -> np.ndarray:
    t = np.arange(round(sr * duration)) / sr
    env = np.exp(-5.0 * t) * (1.0 - np.exp(-250.0 * t))
    sig = 0.6 * np.sin(2 * np.pi * 190.0 * t) + 0.25 * np.sin(2 * np.pi * 380.0 * t)
    sig = sig * env
    sig[0] = 0.0
    sig[-1] = 0.0
    return sig


def _clean_loop(duration: float = 3.0, sr: int = TARGET_SAMPLE_RATE) -> np.ndarray:
    n = round(sr * duration)
    t = np.arange(n) / sr
    # Periodic harmonics completing integer cycles over duration
    f1 = round(110.0 * duration) / duration
    f2 = round(165.0 * duration) / duration
    mod = 0.75 + 0.20 * np.sin(2 * np.pi * (round(1.0 * duration) / duration) * t)
    return 0.45 * mod * (np.sin(2 * np.pi * f1 * t) + 0.4 * np.sin(2 * np.pi * f2 * t))


class FakeRetryGenerator:
    """Returns white noise on attempt 1 (base seed) and clean audio on attempt 2 (seed + 1009)."""

    def __init__(self) -> None:
        self.seeds_seen: list[int] = []

    def generate_raw(self, spec: dict, seed: int, out_path: Path) -> RawAudioResult:
        self.seeds_seen.append(seed)
        sr = TARGET_SAMPLE_RATE
        if len(self.seeds_seen) == 1:
            rng = np.random.default_rng(seed)
            sig = rng.uniform(-0.8, 0.8, round(sr * max(1.0, spec["duration"])))
        else:
            if spec["loop"]:
                sig = _clean_loop(max(2.0, min(6.0, float(spec["duration"]))))
            else:
                sig = _clean_oneshot(float(spec["duration"]) + 0.2)
        _write_wav(out_path, sig, sr)
        return RawAudioResult(
            raw_path=out_path,
            source="https://huggingface.co/stabilityai/stable-audio-3-small-sfx",
            model="stabilityai/stable-audio-3-small-sfx",
            license_name="Stability AI Community License (< $1M USD annual revenue)",
            license_url="https://stability.ai/community-license-agreement",
            extra={"seed": seed},
        )

    def close(self) -> None:
        pass


class AiAudioPipelineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_catalog_schema_and_pilot_selection(self):
        catalog = load_catalog()
        self.assertEqual(len(catalog), 55)
        self.assertEqual(len({item["name"] for item in catalog}), len(catalog))
        valid_categories = {
            "bgm",
            "ambience",
            "transition",
            "fog",
            "ritual",
            "egg",
            "monster_a",
            "monster_b",
            "monster_c",
        }
        for item in catalog:
            self.assertIn(item["category"], valid_categories)
            self.assertIn(item["sourceMode"], {"external_or_loop", "ai_sfx"})
            self.assertTrue(item["prompt"].strip())
            self.assertTrue(item["negativePrompt"].strip())
            if item["name"] == "BGMNight":
                self.assertEqual(item["channels"], 2)
            else:
                self.assertEqual(item["channels"], 1)

        pilot = select_specs(catalog, pilot=True)
        self.assertEqual([p["name"] for p in pilot], PILOT_NAMES)

    def test_qa_rejects_noise_silence_clipping_and_bad_loop(self):
        # 1. Pure uniform white noise
        noise_wav = self.root / "noise.wav"
        noise = np.random.default_rng(1).uniform(-0.7, 0.7, round(TARGET_SAMPLE_RATE * 0.8))
        _write_wav(noise_wav, noise)
        qa_noise = evaluate_audio(noise_wav, target_duration=0.8, loop=False, category="ritual")
        self.assertFalse(qa_noise.passed)
        self.assertTrue(any("spectral flatness" in r.lower() or "noise" in r.lower() for r in qa_noise.reasons))

        # 2. Pure silence
        silent_wav = self.root / "silent.wav"
        _write_wav(silent_wav, np.zeros(round(TARGET_SAMPLE_RATE * 0.8)))
        qa_silent = evaluate_audio(silent_wav, target_duration=0.8, loop=False)
        self.assertFalse(qa_silent.passed)

        # 3. Hard clipping
        clipped_wav = self.root / "clipped.wav"
        t = np.arange(round(TARGET_SAMPLE_RATE * 0.8)) / TARGET_SAMPLE_RATE
        clipped = np.where(np.sin(2 * np.pi * 220 * t) >= 0, 1.0, -1.0)
        _write_wav(clipped_wav, clipped)
        qa_clip = evaluate_audio(clipped_wav, target_duration=0.8, loop=False)
        self.assertFalse(qa_clip.passed)
        self.assertTrue(any("clipping" in r.lower() for r in qa_clip.reasons))

        # 4. Normalized low-crest brick-wall buzz (e.g. ~3 dB crest factor)
        buzz_wav = self.root / "buzz.wav"
        t = np.arange(round(TARGET_SAMPLE_RATE * 0.8)) / TARGET_SAMPLE_RATE
        buzz = 0.7 * np.tanh(6.0 * np.sin(2 * np.pi * 172 * t))
        _write_wav(buzz_wav, buzz)
        qa_buzz = evaluate_audio(buzz_wav, target_duration=0.8, loop=False, category="monster_a")
        self.assertFalse(qa_buzz.passed)
        self.assertTrue(any("crest factor" in r.lower() for r in qa_buzz.reasons))

        # 5. Raw pre-mastering clipping passed via raw_stats
        clean_wav = self.root / "clean_for_raw_check.wav"
        _write_wav(clean_wav, _clean_oneshot(0.8) * 0.7)
        qa_raw_clip = evaluate_audio(
            clean_wav,
            target_duration=0.8,
            loop=False,
            raw_stats={"rawPeak": 1.0, "rawRms": 0.9, "rawCrestDb": 0.9, "rawClipRatio": 0.5},
        )
        self.assertFalse(qa_raw_clip.passed)
        self.assertTrue(any("raw" in r.lower() for r in qa_raw_clip.reasons))

        # 6. Loop seam discontinuity
        bad_loop = self.root / "bad_loop.wav"
        sig = _clean_loop(2.0)
        sig[0] = 0.65
        sig[-1] = -0.65
        _write_wav(bad_loop, sig)
        qa_bad_loop = evaluate_audio(bad_loop, target_duration=2.0, loop=True, category="ambience")
        self.assertFalse(qa_bad_loop.passed)
        self.assertTrue(any("seam" in r.lower() for r in qa_bad_loop.reasons))

    def test_qa_accepts_clean_oneshot_and_loop(self):
        oneshot_wav = self.root / "clean.wav"
        _write_wav(oneshot_wav, _clean_oneshot(0.8) * 0.7)
        qa_one = evaluate_audio(oneshot_wav, target_duration=0.8, loop=False, category="monster_a", expected_channels=1)
        self.assertTrue(qa_one.passed, qa_one.reasons)

        loop_wav = self.root / "clean_loop.wav"
        _write_wav(loop_wav, _clean_loop(3.0))
        qa_loop = evaluate_audio(loop_wav, target_duration=3.0, loop=True, category="ritual", expected_channels=1)
        self.assertTrue(qa_loop.passed, qa_loop.reasons)

    def test_ffmpeg_mastering_oneshot_and_seamless_loop(self):
        raw_one = self.root / "raw_one.wav"
        # Prepend 150ms dead air before a 0.9s clean signal
        dead_air = np.zeros(int(0.15 * TARGET_SAMPLE_RATE))
        _write_wav(raw_one, np.concatenate([dead_air, _clean_oneshot(1.1)]))
        dst_one = self.root / "master_one.wav"
        info_one = master_audio(raw_one, dst_one, target_duration=0.8, channels=1, loop=False, category="fog")
        self.assertEqual(info_one["channels"], 1)
        self.assertAlmostEqual(info_one["seconds"], 0.8, places=3)
        self.assertAlmostEqual(info_one["peakDbfs"], -3.0, delta=0.1)
        qa_one = evaluate_audio(dst_one, target_duration=0.8, loop=False, category="fog", expected_channels=1)
        self.assertTrue(qa_one.passed, qa_one.reasons)

        # Event placed at t=2.5s inside a 6.0s clip should be cleanly extracted to target 1.0s
        raw_delayed = self.root / "raw_delayed.wav"
        lead = np.zeros(int(2.5 * TARGET_SAMPLE_RATE))
        tail = np.zeros(int(2.5 * TARGET_SAMPLE_RATE))
        _write_wav(raw_delayed, np.concatenate([lead, _clean_oneshot(1.0), tail]))
        dst_delayed = self.root / "master_delayed.wav"
        info_delayed = master_audio(raw_delayed, dst_delayed, target_duration=1.0, channels=1, loop=False, category="egg")
        self.assertIn("rawStats", info_delayed)
        qa_delayed = evaluate_audio(
            dst_delayed,
            target_duration=1.0,
            loop=False,
            category="egg",
            expected_channels=1,
            raw_stats=info_delayed["rawStats"],
        )
        self.assertTrue(qa_delayed.passed, qa_delayed.reasons)
        self.assertLess(qa_delayed.metrics["onsetSeconds"], 0.10)

        # Short 4s source expanded to 10s stereo seamless loop
        raw_loop = self.root / "raw_loop.wav"
        _write_wav(raw_loop, _clean_loop(4.0))
        dst_loop = self.root / "master_loop.wav"
        info_loop = master_audio(raw_loop, dst_loop, target_duration=10.0, channels=2, loop=True, category="bgm")
        self.assertEqual(info_loop["channels"], 2)
        data, sr, ch = read_wav_float(dst_loop)
        self.assertEqual(sr, TARGET_SAMPLE_RATE)
        self.assertEqual(ch, 2)
        self.assertEqual(len(data), round(TARGET_SAMPLE_RATE * 10.0))
        qa_loop = evaluate_audio(dst_loop, target_duration=10.0, loop=True, category="bgm", expected_channels=2)
        self.assertTrue(qa_loop.passed, qa_loop.reasons)

    def test_retry_on_noise_and_report_verification(self):
        catalog = load_catalog()
        spec = next(item for item in catalog if item["name"] == "FogWarn")
        gen = FakeRetryGenerator()
        out_dir = self.root / "out"
        report = run_batch([spec], gen, out_dir, max_retries=3)

        self.assertEqual(report["passed"], 1)
        self.assertEqual(report["failed"], 0)
        self.assertEqual(gen.seeds_seen, [spec["seed"], spec["seed"] + 1009])
        item = report["items"][0]
        self.assertEqual(item["attempts"], 2)
        self.assertEqual(item["winningSeed"], spec["seed"] + 1009)
        self.assertFalse(item["attemptHistory"][0]["qa"]["passed"])
        self.assertTrue(item["attemptHistory"][1]["qa"]["passed"])

        report_path = out_dir / "generation_report.json"
        verify_report(report_path)

        # Tampering output file should fail verification
        out_wav = out_dir / "FogWarn.wav"
        out_wav.write_bytes(b"corrupted")
        with self.assertRaises(ValueError):
            verify_report(report_path)

    def test_external_import_requires_provenance_and_dry_run(self):
        ext_dir = self.root / "ext"
        ext_dir.mkdir()
        spec = next(item for item in load_catalog() if item["name"] == "NightAmbience")
        _write_wav(ext_dir / "NightAmbience.wav", _clean_loop(4.0))

        gen = ExternalImportGenerator(ext_dir)
        with self.assertRaises(ValueError):
            gen.generate_raw(spec, spec["seed"], self.root / "tmp.wav")

        (ext_dir / "NightAmbience.provenance.json").write_text(
            json.dumps(
                {
                    "license": "Adobe Firefly Free Commercial",
                    "licenseUrl": "https://www.adobe.com/products/firefly.html",
                    "source": "Adobe Firefly Sound Effects",
                    "model": "Adobe Firefly Audio",
                }
            ),
            encoding="utf-8",
        )
        res = gen.generate_raw(spec, spec["seed"], self.root / "tmp.wav")
        self.assertEqual(res.license_name, "Adobe Firefly Free Commercial")
        self.assertEqual(
            res.extra["externalSha256"],
            hashlib.sha256((ext_dir / "NightAmbience.wav").read_bytes()).hexdigest(),
        )

        # CLI dry-run exits cleanly
        self.assertEqual(generate_main(["--pilot", "--dry-run"]), 0)

    def test_skip_existing_reuses_passed_items(self):
        catalog = load_catalog()
        spec = next(item for item in catalog if item["name"] == "FogWarn")
        out_dir = self.root / "resume_out"

        gen1 = FakeRetryGenerator()
        report1 = run_batch([spec], gen1, out_dir, max_retries=3)
        self.assertEqual(report1["passed"], 1)
        self.assertEqual(len(gen1.seeds_seen), 2)

        # Second run with skip_existing=True should not invoke generator at all
        gen2 = FakeRetryGenerator()
        report2 = run_batch([spec], gen2, out_dir, max_retries=3, skip_existing=True)
        self.assertEqual(report2["passed"], 1)
        self.assertEqual(gen2.seeds_seen, [])
        self.assertEqual(report2["items"][0]["masterSha256"], report1["items"][0]["masterSha256"])

    def test_tone_presets_and_validation(self):
        raw_wav = self.root / "tone_raw.wav"
        _write_wav(raw_wav, _clean_oneshot(0.9))

        info_dark = master_audio(
            raw_wav,
            self.root / "tone_dark.wav",
            target_duration=0.8,
            category="ritual",
            tone_preset="dark_realistic",
        )
        self.assertEqual(info_dark["lowpassHz"], 11500)
        self.assertEqual(info_dark["tonePreset"], "dark_realistic")

        info_arcade = master_audio(
            raw_wav,
            self.root / "tone_arcade.wav",
            target_duration=0.8,
            category="ritual",
            tone_preset="arcade_bright",
        )
        self.assertEqual(info_arcade["lowpassHz"], 14000)
        self.assertEqual(info_arcade["tonePreset"], "arcade_bright")

        with self.assertRaises(ValueError):
            master_audio(
                raw_wav,
                self.root / "tone_bad.wav",
                target_duration=0.8,
                category="ritual",
                tone_preset="unknown_preset",
            )
        with self.assertRaises(ValueError):
            evaluate_audio(
                self.root / "tone_dark.wav",
                target_duration=0.8,
                loop=False,
                tone_preset="unknown_preset",
            )
