"""Verify the static dialogue against the game timeline and archived WAVs."""
from pathlib import Path
import hashlib
import json
import subprocess
import unittest
import wave

ROOT = Path(__file__).resolve().parents[2]


class OpeningVoiceTest(unittest.TestCase):
    def test_voice_timeline(self):
        module = ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/OpeningFilm/OpeningAudio.luau"
        subprocess.run(["lune", "run", str(Path(__file__).with_suffix(".luau")), str(module)], check=True)

    def test_voice_assets(self):
        for group, name, duration in [
            ("Opening", "OpeningVoice1", 3.23254),
            ("Opening", "OpeningVoice2", 2.44710),
            ("Finale", "FinaleVoice", 1.64569),
        ]:
            with self.subTest(name=name):
                folder = ROOT / "Assets/Sounds" / group
                entry = json.loads((folder / "manifest.json").read_text("utf-8"))["sounds"][name]
                path = folder / entry["file"]
                self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), entry["sha256"])
                with wave.open(str(path)) as wav:
                    self.assertEqual((wav.getframerate(), wav.getnchannels(), wav.getsampwidth()), (44100, 1, 2))
                    self.assertAlmostEqual(wav.getnframes() / wav.getframerate(), duration, places=5)
