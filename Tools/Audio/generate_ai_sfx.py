"""Orchestrate AI / external audio generation, FFmpeg mastering, acoustic QA, and seed retries."""
from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from typing import Protocol

if "--ai-worker" not in sys.argv:
    from audio_mastering import find_ffmpeg, master_audio
    from audio_qa import evaluate_audio

ROOT = Path(__file__).resolve().parents[2]
CATALOG_PATH = Path(__file__).with_name("horror_sfx_catalog.json")
DEFAULT_PILOT_DIR = ROOT / ".cache/audio/pilot"
DEFAULT_VENV_PYTHON = ROOT / ".cache/audio/venv-ai/Scripts/python.exe"

PILOT_NAMES = [
    "NightAmbience",
    "RitualAppear",
    "FogWarn",
    "MonsterARoar",
    "EggBreak",
]

STABILITY_LICENSE_NAME = "Stability AI Community License (< $1M USD annual revenue)"
STABILITY_LICENSE_URL = "https://stability.ai/community-license-agreement"

MODEL_ALIASES = {
    "stable_audio_3": {
        "sfx": ("small-sfx", "stabilityai/stable-audio-3-small-sfx"),
        "bgm": ("small-music", "stabilityai/stable-audio-3-small-music"),
    },
    "stable_audio_open_small": {
        "sfx": ("stabilityai/stable-audio-open-small", "stabilityai/stable-audio-open-small"),
        "bgm": ("stabilityai/stable-audio-open-small", "stabilityai/stable-audio-open-small"),
    },
}


@dataclass(frozen=True)
class RawAudioResult:
    raw_path: Path
    source: str
    model: str | None
    license_name: str
    license_url: str
    extra: dict


class AudioGenerator(Protocol):
    def generate_raw(self, spec: dict, seed: int, out_path: Path) -> RawAudioResult:
        """Produce a raw audio file at out_path and return provenance metadata."""
        ...

    def close(self) -> None:
        ...


def check_hf_auth() -> dict:
    """Check whether Hugging Face authentication token exists locally."""
    env_token = bool(os.environ.get("HF_TOKEN") or os.environ.get("HUGGING_FACE_HUB_TOKEN"))
    token_file = Path.home() / ".cache/huggingface/token"
    file_token = token_file.is_file() and bool(token_file.read_text("utf-8").strip())
    return {
        "authenticated": env_token or file_token,
        "envTokenPresent": env_token,
        "tokenFilePresent": file_token,
        "tokenFilePath": str(token_file),
    }


def resolve_ai_python(explicit_python: Path | None = None) -> Path | None:
    """Return Python executable that has stable_audio_3 installed, if available."""
    candidates: list[Path] = []
    if explicit_python is not None:
        candidates.append(explicit_python)
    if DEFAULT_VENV_PYTHON.is_file():
        candidates.append(DEFAULT_VENV_PYTHON)
    candidates.append(Path(sys.executable))

    for candidate in candidates:
        if not candidate.is_file():
            continue
        probe = subprocess.run(
            [str(candidate), "-c", "import stable_audio_3"],
            capture_output=True,
            text=True,
            timeout=20,
        )
        if probe.returncode == 0:
            return candidate
    return None


def _sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class ExternalImportGenerator:
    """Import pre-verified CC0 / Adobe Firefly Free audio files from a directory."""

    def __init__(self, external_dir: Path):
        self.external_dir = external_dir

    def generate_raw(self, spec: dict, seed: int, out_path: Path) -> RawAudioResult:
        name = spec["name"]
        src_file = None
        for ext in (".wav", ".mp3", ".flac", ".ogg"):
            candidate = self.external_dir / f"{name}{ext}"
            if candidate.is_file():
                src_file = candidate
                break
        if src_file is None:
            raise FileNotFoundError(
                f"外部素材目录 {self.external_dir} 中未找到 {name}.wav/.mp3/.flac/.ogg"
            )

        sidecar = self.external_dir / f"{name}.provenance.json"
        prov: dict = {}
        if sidecar.is_file():
            prov = json.loads(sidecar.read_text("utf-8"))

        license_name = prov.get("license")
        license_url = prov.get("licenseUrl") or ""
        if not license_name:
            raise ValueError(
                f"外部素材 {src_file} 缺少商用授权记录（请在 {sidecar} 提供 license 字段）"
            )

        out_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src_file, out_path)
        return RawAudioResult(
            raw_path=out_path,
            source=prov.get("source") or str(src_file),
            model=prov.get("model"),
            license_name=license_name,
            license_url=license_url,
            extra={
                "externalFile": str(src_file),
                "externalSha256": _sha256_file(src_file),
                "seed": seed,
            },
        )

    def close(self) -> None:
        pass


class StableAudioGenerator:
    """Local CPU/GPU generator backed by isolated stable-audio-3 worker subprocess."""

    def __init__(
        self,
        backend: str = "stable_audio_3",
        device: str = "cpu",
        ai_python: Path | None = None,
        steps: int = 8,
        cfg_scale: float = 1.0,
    ):
        if backend not in MODEL_ALIASES:
            raise ValueError(f"Unsupported Stable Audio backend: {backend}")
        self.backend = backend
        self.device = device
        self.steps = steps
        self.cfg_scale = cfg_scale
        self.ai_python = resolve_ai_python(ai_python)
        self._proc: subprocess.Popen[str] | None = None

    def _ensure_ready(self, repo_id: str) -> None:
        auth = check_hf_auth()
        if not auth["authenticated"]:
            raise RuntimeError(
                "未检测到 Hugging Face 访问凭据（HF_TOKEN 或 ~/.cache/huggingface/token）。\n"
                f"1. 访问 https://huggingface.co/{repo_id} 并点击同意 Stability AI Community License；\n"
                "2. 创建 Read Token 并设置环境变量 $env:HF_TOKEN=\"hf_...\" 或运行 "
                f"\"{self.ai_python or DEFAULT_VENV_PYTHON}\" -m huggingface_hub.commands.huggingface_cli login"
            )
        if self.ai_python is None:
            raise RuntimeError(
                "未找到已安装 stable_audio_3 的 Python 环境。请检查 Tools/Audio/requirements-ai.txt "
                "与 .cache/audio/venv-ai。"
            )

    def _ensure_worker(self) -> subprocess.Popen[str]:
        if self._proc is not None and self._proc.poll() is None:
            return self._proc
        assert self.ai_python is not None
        self._proc = subprocess.Popen(
            [str(self.ai_python), str(Path(__file__).resolve()), "--ai-worker"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=sys.stderr,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        return self._proc

    def _model_for_spec(self, spec: dict) -> tuple[str, str]:
        kind = "bgm" if (spec.get("modelKind") == "music" or spec.get("category") == "bgm") else "sfx"
        return MODEL_ALIASES[self.backend][kind]

    def generate_raw(self, spec: dict, seed: int, out_path: Path) -> RawAudioResult:
        model_alias, repo_id = self._model_for_spec(spec)
        self._ensure_ready(repo_id)

        # Enforce >= 6s generation for one-shots and >= 10s for loops so
        # stable-audio-3-small-sfx never collapses into short-duration buzz.
        if spec.get("loop"):
            gen_seconds = min(max(float(spec["duration"]), 10.0), 12.0)
        else:
            gen_seconds = min(max(float(spec["duration"]) + 2.5, 6.0), 12.0)

        neg_prompt = "" if self.cfg_scale <= 1.0 else (spec.get("negativePrompt") or "")

        proc = self._ensure_worker()
        assert proc.stdin is not None and proc.stdout is not None
        req = {
            "backend": self.backend,
            "modelAlias": model_alias,
            "repoId": repo_id,
            "device": self.device,
            "prompt": spec["prompt"],
            "negativePrompt": neg_prompt,
            "duration": gen_seconds,
            "steps": self.steps,
            "cfgScale": self.cfg_scale,
            "seed": seed,
            "outPath": str(out_path),
        }
        proc.stdin.write(json.dumps(req, ensure_ascii=False) + "\n")
        proc.stdin.flush()
        resp_line = proc.stdout.readline()
        if not resp_line:
            raise RuntimeError("AI 音频推理工作进程意外退出，请检查 stderr 日志")
        resp = json.loads(resp_line)
        if not resp.get("ok"):
            raise RuntimeError(resp.get("error") or "AI 音频推理失败")

        return RawAudioResult(
            raw_path=out_path,
            source=f"https://huggingface.co/{repo_id}",
            model=repo_id,
            license_name=STABILITY_LICENSE_NAME,
            license_url=STABILITY_LICENSE_URL,
            extra={
                "modelAlias": model_alias,
                "steps": self.steps,
                "cfgScale": self.cfg_scale,
                "requestedSeconds": gen_seconds,
                "seed": seed,
                "device": self.device,
            },
        )

    def close(self) -> None:
        if self._proc is not None and self._proc.poll() is None:
            try:
                assert self._proc.stdin is not None
                self._proc.stdin.write(json.dumps({"cmd": "quit"}) + "\n")
                self._proc.stdin.flush()
                self._proc.wait(timeout=5)
            except Exception:
                self._proc.kill()
        self._proc = None


class HybridAudioGenerator:
    """Use external CC0/Firefly files when provided, otherwise fall back to Stable Audio."""

    def __init__(
        self,
        external_dir: Path | None,
        ai_generator: StableAudioGenerator | None,
    ):
        self.external = ExternalImportGenerator(external_dir) if external_dir else None
        self.ai = ai_generator

    def generate_raw(self, spec: dict, seed: int, out_path: Path) -> RawAudioResult:
        if self.external is not None:
            name = spec["name"]
            if any((self.external.external_dir / f"{name}{ext}").is_file()
                   for ext in (".wav", ".mp3", ".flac", ".ogg")):
                return self.external.generate_raw(spec, seed, out_path)
        if self.ai is None:
            raise RuntimeError(
                f"{spec['name']} 未找到外部素材，且未启用本地 AI 推理后端"
            )
        return self.ai.generate_raw(spec, seed, out_path)

    def close(self) -> None:
        if self.external:
            self.external.close()
        if self.ai:
            self.ai.close()


def _run_ai_worker_loop() -> None:
    """Persistent worker loop running inside .cache/audio/venv-ai."""
    protocol_out = sys.stdout
    # Keep third-party library prints (e.g. flash_attn notices, download logs) off protocol stdout.
    sys.stdout = sys.stderr
    import numpy as np  # type: ignore
    import soundfile as sf  # type: ignore
    import torch  # type: ignore
    from stable_audio_3 import StableAudioModel  # type: ignore

    loaded_models: dict[str, StableAudioModel] = {}

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        req = json.loads(line)
        if req.get("cmd") == "quit":
            break

        try:
            model_alias = req["modelAlias"]
            repo_id = req["repoId"]
            device = req.get("device") or "cpu"
            if req.get("backend") == "stable_audio_open_small":
                raise RuntimeError(
                    "当前隔离环境安装的是 stable-audio-3（支持 stabilityai/stable-audio-3-small-sfx 与 small-music）。"
                    "如需使用 stable-audio-open-small，请改用 --backend stable_audio_3 或在独立环境安装 stable-audio-tools。"
                )
            cache_key = f"{model_alias}:{device}"
            if cache_key not in loaded_models:
                try:
                    loaded_models[cache_key] = StableAudioModel.from_pretrained(
                        model_alias, device=device, model_half=(device == "cuda")
                    )
                except Exception as exc:
                    msg = str(exc)
                    if "401" in msg or "403" in msg or "gated" in msg.lower():
                        raise RuntimeError(
                            f"访问受限模型 {repo_id} 被拒绝 (401/403)。请在网页端登录 Hugging Face 并同意该模型许可："
                            f"https://huggingface.co/{repo_id}"
                        ) from exc
                    raise

            model = loaded_models[cache_key]
            sample_rate = int(getattr(model.model, "sample_rate", 44100))
            max_cfg_samples = int(model.model_config.get("sample_size", 5292032))
            max_seconds = max(1.0, max_cfg_samples / sample_rate)
            duration = min(float(req["duration"]), max_seconds)

            audio = model.generate(
                prompt=req["prompt"],
                negative_prompt=req.get("negativePrompt") or None,
                duration=duration,
                steps=int(req.get("steps", 8)),
                cfg_scale=float(req.get("cfgScale", 1.0)),
                sample_size=max_cfg_samples,
                seed=int(req["seed"]),
                batch_size=1,
            )
            # audio shape: [batch, channels, samples]
            arr = audio[0].detach().cpu().to(torch.float32).numpy()
            if arr.ndim == 2:
                arr = arr.T  # -> (samples, channels)
            arr = np.clip(arr, -1.0, 1.0)
            out_path = Path(req["outPath"])
            out_path.parent.mkdir(parents=True, exist_ok=True)
            sf.write(str(out_path), arr, sample_rate, subtype="PCM_16")
            protocol_out.write(json.dumps({"ok": True, "sampleRate": sample_rate}) + "\n")
            protocol_out.flush()
        except Exception as exc:
            protocol_out.write(json.dumps({"ok": False, "error": str(exc)}) + "\n")
            protocol_out.flush()


def load_catalog(catalog_path: Path = CATALOG_PATH) -> list[dict]:
    return json.loads(catalog_path.read_text("utf-8"))


def select_specs(
    catalog: list[dict],
    *,
    pilot: bool = False,
    names: list[str] | None = None,
    all_items: bool = False,
) -> list[dict]:
    by_name = {item["name"]: item for item in catalog}
    if all_items:
        return list(catalog)
    if pilot:
        target_names = list(PILOT_NAMES)
    elif names:
        target_names = list(names)
    else:
        raise ValueError("请指定 --pilot、--names 或 --all")

    missing = [n for n in target_names if n not in by_name]
    if missing:
        raise ValueError(f"目录中不存在以下音效名称: {', '.join(missing)}")
    return [by_name[n] for n in target_names]


def generate_item(
    spec: dict,
    generator: AudioGenerator,
    output_dir: Path,
    *,
    max_retries: int = 4,
    denoise: bool = False,
    tone_preset: str = "kid_warm",
) -> dict:
    """Generate, master, and QA-validate one sound item, retrying with incremented seeds on QA failure."""
    name = spec["name"]
    channels = int(spec.get("channels", 1))
    category = spec.get("category", "sfx")
    target_duration = float(spec["duration"])
    loop = bool(spec.get("loop", False))
    base_seed = int(spec["seed"])

    output_dir.mkdir(parents=True, exist_ok=True)
    final_path = output_dir / f"{name}.wav"
    attempts_log: list[dict] = []
    started = time.perf_counter()

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        for attempt in range(1, max_retries + 1):
            attempt_seed = base_seed + (attempt - 1) * 1009
            raw_path = tmp_dir / f"{name}_attempt{attempt}_raw.wav"
            mastered_tmp = tmp_dir / f"{name}_attempt{attempt}_master.wav"

            raw_info = generator.generate_raw(spec, attempt_seed, raw_path)
            master_info = master_audio(
                raw_info.raw_path,
                mastered_tmp,
                target_duration=target_duration,
                channels=channels,
                loop=loop,
                category=category,
                denoise=denoise,
                tone_preset=tone_preset,
            )
            qa = evaluate_audio(
                mastered_tmp,
                target_duration=target_duration,
                loop=loop,
                category=category,
                expected_channels=channels,
                raw_stats=master_info.get("rawStats"),
                tone_preset=tone_preset,
            )
            attempts_log.append(
                {
                    "attempt": attempt,
                    "seed": attempt_seed,
                    "qa": qa.to_dict(),
                }
            )
            if qa.passed:
                shutil.copyfile(mastered_tmp, final_path)
                elapsed = round(time.perf_counter() - started, 3)
                try:
                    rel_out = final_path.resolve().relative_to(ROOT.resolve()).as_posix()
                except ValueError:
                    rel_out = str(final_path)
                return {
                    "name": name,
                    "category": category,
                    "status": "passed",
                    "outputFile": rel_out,
                    "masterSha256": master_info["masterSha256"],
                    "rawSha256": master_info["rawSha256"],
                    "winningSeed": attempt_seed,
                    "attempts": attempt,
                    "elapsedSeconds": elapsed,
                    "mastering": master_info,
                    "qa": qa.to_dict(),
                    "provenance": {
                        "source": raw_info.source,
                        "model": raw_info.model,
                        "license": raw_info.license_name,
                        "licenseUrl": raw_info.license_url,
                        "prompt": spec["prompt"],
                        "negativePrompt": spec.get("negativePrompt", ""),
                        **raw_info.extra,
                    },
                    "attemptHistory": attempts_log,
                }

    elapsed = round(time.perf_counter() - started, 3)
    return {
        "name": name,
        "category": category,
        "status": "failed",
        "attempts": max_retries,
        "elapsedSeconds": elapsed,
        "attemptHistory": attempts_log,
    }


def _load_existing_passed(report_path: Path, output_dir: Path) -> dict[str, dict]:
    """Load previously passed items whose WAV on disk still matches recorded masterSha256."""
    if not report_path.is_file():
        return {}
    try:
        prev = json.loads(report_path.read_text("utf-8"))
    except Exception:
        return {}
    reusable: dict[str, dict] = {}
    for item in prev.get("items") or []:
        if item.get("status") != "passed":
            continue
        name = item.get("name")
        if not name:
            continue
        wav_path = output_dir / f"{name}.wav"
        if not wav_path.is_file():
            continue
        if _sha256_file(wav_path) == item.get("masterSha256"):
            reusable[name] = item
    return reusable


def _write_report(report_path: Path, output_dir: Path, results: list[dict]) -> dict:
    passed = sum(1 for r in results if r["status"] == "passed")
    failed = len(results) - passed
    report = {
        "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "outputDir": str(output_dir),
        "total": len(results),
        "passed": passed,
        "failed": failed,
        "items": results,
    }
    report_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return report


def run_batch(
    specs: list[dict],
    generator: AudioGenerator,
    output_dir: Path,
    *,
    max_retries: int = 4,
    denoise: bool = False,
    skip_existing: bool = False,
    tone_preset: str = "kid_warm",
) -> dict:
    output_dir.mkdir(parents=True, exist_ok=True)
    report_path = output_dir / "generation_report.json"
    reusable = _load_existing_passed(report_path, output_dir) if skip_existing else {}
    results: list[dict] = []
    total = len(specs)
    try:
        for idx, spec in enumerate(specs, 1):
            name = spec["name"]
            prev = reusable.get(name)
            if (
                prev is not None
                and prev.get("provenance", {}).get("prompt") == spec["prompt"]
                and prev.get("mastering", {}).get("seconds") == round(float(spec["duration"]), 4)
            ):
                results.append(prev)
                print(f"[{idx}/{total}] {name}: skipped (already passed)", flush=True)
                _write_report(report_path, output_dir, results)
                continue

            item = generate_item(
                spec,
                generator,
                output_dir,
                max_retries=max_retries,
                denoise=denoise,
                tone_preset=tone_preset,
            )
            results.append(item)
            print(
                f"[{idx}/{total}] {name}: {item['status']} "
                f"(attempts={item['attempts']}, {item['elapsedSeconds']}s)",
                flush=True,
            )
            _write_report(report_path, output_dir, results)
    finally:
        generator.close()

    return _write_report(report_path, output_dir, results)


def build_dry_run_summary(specs: list[dict], backend: str, external_dir: Path | None) -> dict:
    ffmpeg_path = find_ffmpeg()
    hf_auth = check_hf_auth()
    ai_python = resolve_ai_python()
    return {
        "dryRun": True,
        "ffmpeg": ffmpeg_path,
        "backend": backend,
        "externalDir": str(external_dir) if external_dir else None,
        "aiPython": str(ai_python) if ai_python else None,
        "huggingfaceAuth": hf_auth,
        "selectedCount": len(specs),
        "items": [
            {
                "name": s["name"],
                "category": s.get("category"),
                "duration": s["duration"],
                "channels": s.get("channels", 1),
                "loop": s["loop"],
                "sourceMode": s.get("sourceMode"),
                "seed": s["seed"],
                "prompt": s["prompt"],
                "negativePrompt": s.get("negativePrompt", ""),
            }
            for s in specs
        ],
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pilot", action="store_true", help="Run the 5-item representative pilot")
    parser.add_argument("--names", nargs="+", help="Specific sound names from catalog")
    parser.add_argument("--all", action="store_true", help="Run all 48 catalog items")
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_PILOT_DIR)
    parser.add_argument(
        "--backend",
        choices=["auto", "stable_audio_3", "stable_audio_open_small", "external"],
        default="auto",
    )
    parser.add_argument("--external-dir", type=Path, default=None)
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--steps", type=int, default=8)
    parser.add_argument("--cfg-scale", type=float, default=1.0)
    parser.add_argument("--max-retries", type=int, default=4)
    parser.add_argument("--skip-existing", action="store_true", help="Skip items already passed in output-dir report")
    parser.add_argument(
        "--tone-preset",
        choices=["kid_warm", "dark_realistic", "arcade_bright"],
        default="kid_warm",
        help="Mastering lowpass & QA preset (default: kid_warm)",
    )
    parser.add_argument("--denoise", action="store_true", help="Enable optional ffmpeg afftdn broadband denoise")
    parser.add_argument("--no-denoise", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--ai-worker", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args(argv)

    if args.ai_worker:
        _run_ai_worker_loop()
        return 0

    catalog = load_catalog()
    specs = select_specs(catalog, pilot=args.pilot, names=args.names, all_items=args.all)

    if args.dry_run:
        summary = build_dry_run_summary(specs, args.backend, args.external_dir)
        print(json.dumps(summary, indent=2, ensure_ascii=False))
        return 0

    if args.backend == "external":
        if not args.external_dir:
            raise ValueError("--backend external 需要提供 --external-dir")
        generator: AudioGenerator = ExternalImportGenerator(args.external_dir)
    else:
        ai_backend = "stable_audio_3" if args.backend == "auto" else args.backend
        ai_gen = StableAudioGenerator(
            backend=ai_backend,
            device=args.device,
            steps=args.steps,
            cfg_scale=args.cfg_scale,
        )
        generator = HybridAudioGenerator(args.external_dir, ai_gen)

    report = run_batch(
        specs,
        generator,
        args.output_dir,
        max_retries=args.max_retries,
        denoise=bool(args.denoise and not args.no_denoise),
        skip_existing=args.skip_existing,
        tone_preset=args.tone_preset,
    )
    print(
        f"Completed {report['passed']}/{report['total']} passed; "
        f"report written to {args.output_dir / 'generation_report.json'}"
    )
    return 0 if report["failed"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
