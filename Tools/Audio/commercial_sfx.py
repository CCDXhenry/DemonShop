"""Build or verify deterministic local WAV masters and their project provenance."""
import argparse
import hashlib
import io
import json
import shutil
import tempfile
import wave
from pathlib import Path

import numpy as np

import generate_demonshop_sounds as recipes
from horror_sfx_recipes import SPECS, synthesize

ROOT = Path(__file__).resolve().parents[2]
SOUNDS = ROOT / "Assets/Sounds"
MASTERS = SOUNDS / "Commercial"
DATE = "2026-12-03"  # Recipe edition, independent of rebuild time.


def explosion():
    sr = recipes.SAMPLE_RATE
    t = np.arange(round(sr * 0.48)) / sr
    noise = np.random.default_rng(603).uniform(-1, 1, len(t))
    rumble = np.convolve(noise, np.ones(32) / 32, mode="same")
    body = np.sin(2 * np.pi * (39 * t + 4 * (1 - np.exp(-18 * t))))
    return (body * np.exp(-10*t) + rumble * 2 * np.exp(-7*t)
            + noise * 0.55 * np.exp(-65*t)), 1


def encode(signal, channels, loop=False):
    sr = recipes.SAMPLE_RATE
    fade = min(len(signal)//2, sr//500)
    samples = signal.copy()
    ramp = np.linspace(0, 1, fade)
    if loop:
        # Join the final and initial samples at a shared, smoothly approached seam.
        join = (samples[0] + samples[-1]) / 2
        blend = .5 - .5 * np.cos(np.pi * ramp)
        samples[:fade] = blend * samples[:fade] + (1 - blend) * join
        samples[-fade:] = blend[::-1] * samples[-fade:] + (1 - blend[::-1]) * join
    else:
        samples[:fade] *= ramp
        samples[-fade:] *= ramp[::-1]
    peak = np.max(np.abs(samples))
    if not np.isfinite(peak) or peak == 0:
        raise ValueError("Silent or invalid signal")
    pcm = np.rint(samples / peak * 23197).astype("<i2")
    if channels == 2:
        pcm = np.column_stack((pcm, pcm))
    output = io.BytesIO()
    with wave.open(output, "wb") as wav:
        wav.setparams((channels, 2, sr, 0, "NONE", "not compressed"))
        wav.writeframes(pcm.tobytes())
    return output.getvalue()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def build(check=False):
    manifest = json.loads((SOUNDS / "audio_manifest.json").read_text("utf-8"))
    ledger = {}
    if not check:
        MASTERS.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for name, recipe in {**recipes.SYNTHESIZERS, "ExplosionSound": explosion}.items():
            signal, channels = recipe()
            data = encode(signal, channels)
            destination = MASTERS / (name + ".wav")
            row = dict(template=name, file=destination.name, sha256=digest(data),
                       channels=channels, seconds=round(len(signal)/recipes.SAMPLE_RATE, 4),
                       recipe=recipe.__name__, source="Tools/Audio/" + Path(recipe.__code__.co_filename).name,
                       date=DATE, service=None, model=None, plan=None,
                       basis="Project-local oscillator and seeded noise synthesis; no imported samples")
            if name in recipes.SYNTHESIZERS:
                old = manifest["sounds"][name]
                reference = Path(tmp) / "reference.mp3"
                recipes.export_mp3(signal, recipes.SAMPLE_RATE, channels, reference)
                local_hash = digest(reference.read_bytes())
                if not (local_hash ==
                        digest((SOUNDS / old["file"]).read_bytes())):
                    raise ValueError("Unverified legacy bytes: " + name)
                row["legacyMp3"] = {"file": old["file"], "sha256": local_hash}
                if old["sha256"] == local_hash:
                    row["legacyMp3"]["assetId"] = old["assetId"]
            ledger[name] = row
            if check:
                if destination.read_bytes() != data:
                    raise ValueError("Unverified WAV: " + name)
            else:
                destination.write_bytes(data)
    record = MASTERS / "provenance.json"
    existing_record = json.loads(record.read_text("utf-8")) if (check and record.is_file()) else {}
    for spec in SPECS:
        name = spec["name"]
        destination = MASTERS / (name + ".wav")
        existing_entry = existing_record.get(name) if check else None
        if check and isinstance(existing_entry, dict) and existing_entry.get("recipe") in {"stable_audio_3", "external"}:
            if (
                not existing_entry.get("license")
                or not existing_entry.get("licenseUrl")
                or not existing_entry.get("source")
                or not existing_entry.get("sha256")
                or existing_entry.get("qaPassed") is not True
            ):
                raise ValueError("Incomplete commercial provenance: " + name)
            if not destination.is_file() or digest(destination.read_bytes()) != existing_entry["sha256"]:
                raise ValueError("Unverified WAV: " + name)
            ledger[name] = existing_entry
            continue

        channels = 1
        signal = synthesize(spec, recipes.SAMPLE_RATE)
        data = encode(signal, channels, loop=spec["loop"])
        ledger[name] = dict(
            template=("SoundService.BGMNight" if name == "BGMNight"
                      else "ReplicatedStorage.Sounds.Horror." + name),
            file=destination.name, sha256=digest(data), seed=spec["seed"],
            channels=channels, seconds=spec["duration"], loop=spec["loop"],
            recipe="synthesize", source="Tools/Audio/horror_sfx_recipes.py",
            catalog="Tools/Audio/horror_sfx_catalog.json", date=DATE,
            basis="Project-local oscillator and seeded noise synthesis; no imported samples",
        )
        if check:
            if destination.read_bytes() != data:
                raise ValueError("Unverified WAV: " + name)
        else:
            destination.write_bytes(data)
    if check:
        if ledger != existing_record:
            raise ValueError("Provenance mismatch")
        if set(p.name for p in MASTERS.iterdir()) != {r["file"] for r in ledger.values()} | {record.name}:
            raise ValueError("Unregistered file in release directory")
    else:
        record.write_text(json.dumps(ledger, indent=2) + "\n", encoding="utf-8")
    print(f"{len(ledger)} local WAV masters; {len(recipes.SYNTHESIZERS)} legacy MP3 matches")


def verify_report(report_path: Path) -> None:
    """Verify every passed entry in an AI/external generation_report.json against files on disk."""
    report = json.loads(report_path.read_text("utf-8"))
    items = report.get("items") or []
    if not items:
        raise ValueError(f"No items found in generation report: {report_path}")
    passed_count = 0
    for item in items:
        if item.get("status") != "passed":
            continue
        qa = item.get("qa") or {}
        if not qa.get("passed"):
            raise ValueError(f"QA not passed for report item: {item.get('name')}")
        prov = item.get("provenance") or {}
        if not prov.get("license") or not prov.get("source"):
            raise ValueError(f"Incomplete provenance for report item: {item.get('name')}")
        out_file = Path(item["outputFile"])
        if not out_file.is_absolute():
            out_file = (ROOT / out_file).resolve()
        if not out_file.is_file():
            raise ValueError(f"Missing output file for report item: {out_file}")
        actual_sha = digest(out_file.read_bytes())
        expected_sha = item.get("masterSha256")
        if actual_sha != expected_sha:
            raise ValueError(
                f"SHA-256 mismatch for {item.get('name')}: {actual_sha} != {expected_sha}"
            )
        passed_count += 1
    if passed_count == 0:
        raise ValueError(f"No passed items verified in {report_path}")
    print(f"Verified {passed_count} passed audio items in {report_path}")


def promote_report(report_path: Path) -> None:
    """Promote verified Batch WAVs into Assets/Sounds/Commercial and update provenance.json."""
    verify_report(report_path)
    record = MASTERS / "provenance.json"
    if not record.is_file():
        build(check=False)
    ledger = json.loads(record.read_text("utf-8"))
    report = json.loads(report_path.read_text("utf-8"))
    spec_by_name = {s["name"]: s for s in SPECS}

    promoted = 0
    for item in report.get("items") or []:
        if item.get("status") != "passed":
            continue
        name = item["name"]
        src_file = Path(item["outputFile"])
        if not src_file.is_absolute():
            src_file = (ROOT / src_file).resolve()
        dst_file = MASTERS / f"{name}.wav"
        shutil.copyfile(src_file, dst_file)
        actual_sha = digest(dst_file.read_bytes())
        if actual_sha != item["masterSha256"]:
            raise ValueError(f"Promoted WAV hash mismatch for {name}")

        prov = item["provenance"]
        mastering = item["mastering"]
        spec = spec_by_name.get(name, {})
        model = prov.get("model")
        recipe = "stable_audio_3" if model and "stable-audio" in model else "external"
        ledger[name] = dict(
            template=("SoundService.BGMNight" if name == "BGMNight"
                      else "ReplicatedStorage.Sounds.Horror." + name),
            file=dst_file.name,
            sha256=actual_sha,
            rawSha256=item.get("rawSha256"),
            seed=item.get("winningSeed", spec.get("seed")),
            channels=mastering["channels"],
            seconds=mastering["seconds"],
            loop=mastering["loop"],
            recipe=recipe,
            source=prov["source"],
            model=model,
            license=prov["license"],
            licenseUrl=prov.get("licenseUrl") or "",
            prompt=prov.get("prompt", spec.get("prompt", "")),
            catalog="Tools/Audio/horror_sfx_catalog.json",
            date="2026-12-04",
            qaPassed=True,
            basis="Stable Audio 3 open weights under Stability AI Community License (< $1M USD annual revenue) + local FFmpeg mastering",
        )
        promoted += 1

    tmp = record.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(ledger, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(record)
    build(check=True)
    print(f"Promoted {promoted} commercial audio masters into {MASTERS}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--verify-report", type=Path)
    parser.add_argument("--promote-report", type=Path)
    args = parser.parse_args()
    if args.promote_report:
        promote_report(args.promote_report)
    elif args.verify_report:
        verify_report(args.verify_report)
    else:
        build(args.check)

