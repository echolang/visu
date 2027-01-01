"""Which kind a kit's part is, by its name."""

import unittest

from visu_io import kit


class KitTest(unittest.TestCase):
    def test_a_part_takes_the_kind_its_name_begins_with(self):
        kinds = {"ledge": {"lods": [1]}, "ledge_low": {"lods": [2]}}
        self.assertEqual(kit.kind_of("ledge_03", kinds)["lods"], [1])
        self.assertEqual(kit.kind_of("ledge_low_01", kinds)["lods"], [2])

    def test_a_part_of_no_kind_is_refused(self):
        with self.assertRaises(ValueError):
            kit.kind_of("pebble_01", {"ledge": {}})
