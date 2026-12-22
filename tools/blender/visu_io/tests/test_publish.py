from pathlib import Path
from unittest.mock import MagicMock
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parent))
sys.modules.setdefault("bpy", MagicMock())
sys.modules.setdefault("mathutils", MagicMock())

from visu_io import publish


def test_maps_take_the_size_of_their_atlas():
    spec = {"size": 1024, "sizes": {"flame": 64}, "halves": ["rough"]}
    size, maps = publish.texels(spec, "ironwork")
    assert size == 1024
    assert maps == {"albedo": 1024, "normal": 1024, "rough": 512, "ao": 512, "metal": 512}
    assert publish.texels(spec, "flame")[1]["albedo"] == 64
    assert publish.texels({}, "any")[0] == 2048


def test_a_material_may_not_have_the_models_name():
    publish.distinct("cart", ["timber"])
    with pytest.raises(ValueError, match="rename it"):
        publish.distinct("cart", ["timber", "cart"])
