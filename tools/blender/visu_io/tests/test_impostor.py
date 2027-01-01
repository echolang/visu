"""The atlas axes, which visu/impostor.glsl reads back with the same formulas."""

import unittest

from visu_io import impostor


class ImpostorTest(unittest.TestCase):
    def test_every_picture_has_its_own_direction_over_the_horizon(self):
        seen = {tuple(round(v, 5) for v in impostor.direction(i, j, 8)) for i in range(8) for j in range(8)}
        self.assertEqual(len(seen), 64)
        self.assertGreaterEqual(min(d[1] for d in seen), 0.0)

    def test_the_corners_and_edges_lie_on_the_horizon(self):
        for k in range(8):
            for i, j in ((0, k), (7, k), (k, 0), (k, 7)):
                self.assertAlmostEqual(impostor.direction(i, j, 8)[1], 0.0, places=6)

    def test_the_middle_looks_straight_down(self):
        self.assertAlmostEqual(impostor.direction(1, 1, 3)[1], 1.0, places=6)

    def test_axes_stand_square_and_right_handed(self):
        dot = lambda a, b: sum(x * y for x, y in zip(a, b))
        for i in range(8):
            for j in range(8):
                d = impostor.direction(i, j, 8)
                right, up = impostor.axes(d)
                for pair in ((right, up), (right, d), (up, d)):
                    self.assertAlmostEqual(dot(*pair), 0.0, places=6)
                self.assertAlmostEqual(dot(up, up), 1.0, places=6)
                self.assertGreaterEqual(up[1], -1e-9)

    def test_from_the_front_right_is_right(self):
        right, up = impostor.axes((0.0, 0.0, 1.0))
        self.assertEqual(tuple(round(v, 6) for v in right), (1.0, 0.0, 0.0))
        self.assertEqual(tuple(round(v, 6) for v in up), (0.0, 1.0, 0.0))


if __name__ == "__main__":
    unittest.main()
