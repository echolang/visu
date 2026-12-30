"""How two levels are told apart, and what the report says."""

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import numpy as np

from visu_io import levels
from visu_io.levelerror import error_at


def pictures(*wide):
    """Grey squares `wide` points large on black, one picture each."""
    out = []
    for w in wide:
        p = np.zeros((480, 480, 3), "f")
        p[100 : 100 + w, 100 : 100 + w] = 0.5
        out.append(p)
    return out


class Levels(unittest.TestCase):
    empty = pictures(0)

    def test_the_same_picture_changes_nothing(self):
        self.assertEqual(levels.share(pictures(200), pictures(200), self.empty, 400), 0)

    def test_a_lost_half_shows(self):
        self.assertGreater(levels.share(pictures(200), pictures(100), self.empty, 400), 50)

    def test_a_thin_loss_goes_with_distance(self):
        near = levels.share(pictures(200), pictures(196), self.empty, 480)
        far = levels.share(pictures(200), pictures(196), self.empty, 12)
        self.assertGreater(near, 0)
        self.assertLess(far, near + 1e-6)

    def test_more_may_change_of_what_is_small(self):
        self.assertAlmostEqual(levels.allowed(400), 3.5)
        self.assertGreater(levels.allowed(40), levels.allowed(200))
        self.assertGreater(levels.allowed(40, True), levels.allowed(40))

    def test_dots_halve_with_twice_the_metres(self):
        self.assertAlmostEqual(levels.dots(1, 10), 2 * levels.dots(1, 20))

    def test_an_impostor_does_once_a_texel_is_a_pixel(self):
        # 12 m in 256 texels: 47 mm each
        self.assertAlmostEqual(levels.texel_error(12, 256), 46.875)

    def test_the_report_names_what_is_far_off(self):
        row = dict(plant=False, model="a.glb", part="a", written=[error_at(10), error_at(10), 5], measured=[error_at(11), error_at(40), None])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "l.json"
            path.write_text(json.dumps([row]))
            said = levels.report([str(path)])
        self.assertEqual(len(said), 3)
        self.assertIn("level 2", said[0])
        self.assertIn("too soon", said[0])
        self.assertIn("level 3", said[1])

    def test_written_errors_are_not_measured(self):
        self.assertFalse(levels.fill([{"name": "a", "error": [1]}], set(), Path("nowhere.glb")))
