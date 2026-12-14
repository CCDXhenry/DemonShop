import unittest
import numpy as np

from horror_sfx_recipes import SPECS, synthesize


class HorrorSfxTests(unittest.TestCase):
    def test_catalog_and_seeded_loop(self):
        self.assertEqual(len(SPECS), 55)
        names = {item["name"] for item in SPECS}
        self.assertTrue({"MonsterADie", "MonsterBDie", "MonsterCDie"} <= names)
        self.assertTrue(names.isdisjoint({"MonsterBDeathFX", "MonsterCDeathFX"}))
        spec = next(spec for spec in SPECS if spec['name'] == 'ChaseHeartbeat')
        first = synthesize(spec, 44100)
        second = synthesize(spec, 44100)
        np.testing.assert_array_equal(first, second)
        self.assertEqual(len(first), 105840)
        self.assertLess(abs(first[0] - first[-1]), np.max(np.abs(first)) * 0.02)
        self.assertGreater(np.max(np.abs(first)), 0.05)

