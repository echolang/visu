import json
import struct
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parent))

from visu_io import check, vmat


def _glb(path: Path, quads: list[dict], name="slab", tangents=True) -> Path:
    """Upright unit quads, each {uv: (u0, v0, u1, v1), flip: bool}."""
    pos, nrm, uv, tan, idx = [], [], [], [], []
    for i, q in enumerate(quads):
        base = len(pos)
        z = i * 0.02
        pos += [(-0.5, 0, z), (0.5, 0, z), (0.5, 1, z), (-0.5, 1, z)]
        nrm += [(0, 0, -1 if q.get("flip") else 1)] * 4
        tan += [(1, 0, 0, 1)] * 4
        u0, v0, u1, v1 = q["uv"]
        uv += [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
        idx += [base, base + 1, base + 2, base, base + 2, base + 3]
    blob, views, accessors, attributes = b"", [], [], {}
    fields = [("POSITION", "VEC3", pos), ("NORMAL", "VEC3", nrm), ("TEXCOORD_0", "VEC2", uv)]
    if tangents:
        fields.append(("TANGENT", "VEC4", tan))
    for key, kind, rows in fields:
        data = b"".join(struct.pack(f"<{len(r)}f", *r) for r in rows)
        attributes[key] = len(accessors)
        accessors.append({"bufferView": len(views), "componentType": 5126, "count": len(rows), "type": kind})
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        blob += data
    data = struct.pack(f"<{len(idx)}I", *idx)
    accessors.append({"bufferView": len(views), "componentType": 5125, "count": len(idx), "type": "SCALAR"})
    views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
    blob += data
    doc = {
        "nodes": [{"name": name, "mesh": 0}],
        "meshes": [{"primitives": [{"attributes": attributes, "indices": len(accessors) - 1, "material": 0}]}],
        "materials": [{"name": "m"}],
        "accessors": accessors,
        "bufferViews": views,
    }
    text = json.dumps(doc).encode()
    text += b" " * (-len(text) % 4)
    path.write_bytes(
        struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob))
        + struct.pack("<I4s", len(text), b"JSON") + text
        + struct.pack("<I4s", len(blob), b"BIN\0") + blob
    )
    return path


def test_a_clean_mesh_has_no_problems(tmp_path: Path):
    path = _glb(tmp_path / "a.glb", [{"uv": (0, 0, 0.4, 0.4)}, {"uv": (0.5, 0, 0.9, 0.4)}])
    assert check.problems(path, 4) == []


def test_each_fault_is_named(tmp_path: Path):
    twice = _glb(tmp_path / "b.glb", [{"uv": (0, 0, 0.4, 0.4)}, {"uv": (0, 0, 0.4, 0.4)}])
    assert "used twice" in check.problems(twice)[0]
    assert check.problems(twice, baked=False) == []
    assert "budget 3" in check.problems(twice, 3, baked=False)[0]
    uneven = _glb(tmp_path / "c.glb", [{"uv": (0, 0, 0.6, 0.6)}, {"uv": (0.7, 0, 0.9, 0.2)}])
    assert "density" in check.problems(uneven)[0]
    flipped = _glb(tmp_path / "d.glb", [{"uv": (0, 0, 0.4, 0.4), "flip": True}])
    assert "other way" in check.problems(flipped)[0]
    bare = _glb(tmp_path / "e.glb", [{"uv": (0, 0, 0.4, 0.4)}], tangents=False)
    assert "TANGENT" in check.problems(bare)[0]


def test_an_export_keeps_what_was_tuned_by_hand(tmp_path: Path):
    path = tmp_path / "hide.vmat"
    vmat.dump(path, {"albedo": "old", "roughnessFactor": 0.2, "specular": 0.7, "crop": True})
    got = vmat.merge(path, {"albedo": "new", "roughnessFactor": 1.0})
    assert got == {"albedo": "new", "roughnessFactor": 1.0, "specular": 0.7, "crop": True}
    assert vmat.merge(tmp_path / "none.vmat", {"albedo": "new"}) == {"albedo": "new"}


def test_a_tree_may_lean_off_its_origin(tmp_path):
    path = _glb(tmp_path / "slab.glb", [{"uv": (0, 0, 1, 1)}])
    doc, blob = check.read(path)
    assert not any("middle" in line for line in check.problems(path, centred=False))
