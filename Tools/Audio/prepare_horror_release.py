"""Prepare the approved local horror batch for the existing resumable Roblox release tool."""
import json
from pathlib import Path

from commercial_sfx import MASTERS, ROOT, SPECS, build
from resume_audio import AudioBatch, locked

PLACE_ID = 110812537538556
UNIVERSE_ID = 10776291771
BATCH = ROOT / ".cache/audio/horror-commercial-release.json"
MANIFEST = ROOT / "Assets/Sounds/horror_audio_manifest.json"


def template_tuning(name):
    if name == "BGMNight":
        return dict(volume=0.18, rollOffMinDistance=8, rollOffMaxDistance=65)
    if name.startswith("Monster"):
        quiet = name.endswith(("Breathing", "Footstep"))
        return dict(volume=0.22 if quiet else 0.58, rollOffMinDistance=6,
                    rollOffMaxDistance=38 if quiet else 72)
    if name.endswith("Ambience") or name in {"ChaseHeartbeat", "RitualHum", "RitualDanger", "EggHeartbeat"}:
        return dict(volume=0.20, rollOffMinDistance=5, rollOffMaxDistance=42)
    return dict(volume=0.54, rollOffMinDistance=8, rollOffMaxDistance=65)


def prepare():
    build(check=True)
    ledger = json.loads((MASTERS / "provenance.json").read_text("utf-8"))
    release = AudioBatch(BATCH, ROOT)
    specs = [*SPECS, {"name": "ExplosionSound", "loop": False}]
    items = []
    for spec in specs:
        name = spec["name"]
        record = ledger[name]
        items.append(dict(
            name=name, category="Combat" if name == "ExplosionSound" else "Horror",
            file=(MASTERS / record["file"]).relative_to(ROOT).as_posix(),
            state="candidate", sha256=record["sha256"], selectedSha256=record["sha256"],
            loop=spec["loop"], tuning=template_tuning(name),
        ))
    BATCH.parent.mkdir(parents=True, exist_ok=True)
    with locked(BATCH):
        if not BATCH.exists():
            release.save(dict(source="commercial_sfx", placeId=PLACE_ID,
                              universeId=UNIVERSE_ID, items=items))
        else:
            previous = release.load()
            if any(previous.get(k) != v for k, v in dict(source="commercial_sfx",
                    placeId=PLACE_ID, universeId=UNIVERSE_ID).items()):
                raise ValueError("Different release target")
            for old, item in zip(previous["items"], items, strict=True):
                if any(old.get(key) != value for key, value in item.items() if key != "tuning"):
                    raise ValueError("Release inputs changed. Preserve the existing receipts.")
                if "studioBaseline" in old and old.get("tuning") != item["tuning"]:
                    raise ValueError("Tuning changed after Studio baseline")
                old["tuning"] = item["tuning"]
            release.save(previous)
    release.configure("group", 33977495, "DemonShop_", MASTERS, MANIFEST)
    print(f"{len(items)} commercial audio entries ready for the resumable release")


if __name__ == "__main__":
    prepare()

