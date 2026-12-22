"""Look over an exported `.glb` before it is cooked. Plain Python, so it runs anywhere.

    python3 check.py bed.glb --triangles 60000

`problems` answers one line per thing that would show in the game.
"""

from __future__ import annotations

import json
import math
import struct
import sys
from pathlib import Path

_COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
_FORMATS = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
_GRID = 512


def read(path: Path) -> tuple[dict, bytes]:
    data = Path(path).read_bytes()
    if data[:4] != b"glTF":
        raise ValueError(f"{path}: not a .glb")
    size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20 : 20 + size])
    return doc, data[20 + size + 8 :]


def _accessor(doc: dict, blob: bytes, index: int) -> list[tuple]:
    a = doc["accessors"][index]
    view = doc["bufferViews"][a["bufferView"]]
    n = _COMPONENTS[a["type"]]
    form = "<" + _FORMATS[a["componentType"]] * n
    size = struct.calcsize(form)
    stride = view.get("byteStride", size)
    start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
    return [struct.unpack_from(form, blob, start + i * stride) for i in range(a["count"])]


def problems(
    path: Path,
    triangles: int = 0,
    overlap: float = 0.02,
    density: float = 1.6,
    baked: bool = True,
    centred: bool = True,
    grounded: bool = True,
    slivers: float = 0.005,
) -> list[str]:
    """What is wrong with the full-detail meshes of `path`; empty when nothing is.

    `triangles` is the budget (0 = any), `overlap` the share of used texels two surfaces may
    share, `density` how far the texel density of the middle 80% of the surface may spread.
    A mesh with tiling maps passes `baked=False`: its UVs may overlap.
    Something that grows from its origin (a tree) passes `centred=False`, and
    one that is partly buried `grounded=False`. `slivers` is the share of faces that may look the
    other way than their normals: thinned folds of a scan have some.
    """
    doc, blob = read(path)
    out: list[str] = []
    total = 0
    low, high = [math.inf] * 3, [-math.inf] * 3
    atlases: dict[int, dict] = {}
    for node in doc.get("nodes", []):
        if "mesh" not in node:
            continue
        name = node.get("name", "?")
        if any(abs(a - b) > 1e-5 for a, b in zip(node.get("scale", (1, 1, 1)), (1, 1, 1))):
            out.append(f"{name}: node is scaled {node['scale']}, apply it")
        if name.startswith(("_L", "$L")):
            continue
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            at = prim["attributes"]
            slot = doc.get("materials", [{}])[prim.get("material", 0)].get("name", "?")
            missing = [k for k in ("NORMAL", "TEXCOORD_0", "TANGENT") if k not in at]
            if missing:
                out.append(f"{name}/{slot}: no {', '.join(missing)}")
                continue
            pos = _accessor(doc, blob, at["POSITION"])
            nrm = _accessor(doc, blob, at["NORMAL"])
            uv = _accessor(doc, blob, at["TEXCOORD_0"])
            idx = [i[0] for i in _accessor(doc, blob, prim["indices"])]
            total += len(idx) // 3
            for p in pos:
                low = [min(a, b) for a, b in zip(low, p)]
                high = [max(a, b) for a, b in zip(high, p)]
            flipped = 0
            atlas = atlases.setdefault(slot, {"cells": {}, "density": []})
            for t in range(0, len(idx), 3):
                a, b, c = idx[t : t + 3]
                n = _cross(_sub(pos[b], pos[a]), _sub(pos[c], pos[a]))
                area = math.hypot(*n) / 2
                if area < 1e-12:
                    continue
                s = [nrm[a][k] + nrm[b][k] + nrm[c][k] for k in range(3)]
                if sum(x * y for x, y in zip(n, s)) < 0:
                    flipped += 1
                (ua, va), (ub, vb), (uc, vc) = uv[a], uv[b], uv[c]
                span = abs((ub - ua) * (vc - va) - (uc - ua) * (vb - va)) / 2
                atlas["density"].append((math.sqrt(span / area), area))
                if baked:
                    _raster(atlas["cells"], (uv[a], uv[b], uv[c]))
            if flipped > len(idx) / 3 * slivers:
                out.append(f"{name}/{slot}: {flipped} of {len(idx) // 3} faces look the other way than their normals")
    if total == 0:
        return out + ["no full-detail mesh"]
    if triangles and total > triangles:
        out.append(f"{total} triangles, budget {triangles}")
    if grounded and abs(low[1]) > 0.02:
        out.append(f"stands at y {low[1]:.3f}, not on the ground")
    middle = [(low[k] + high[k]) / 2 for k in (0, 2)]
    if centred and max(map(abs, middle)) > 0.05:
        out.append(f"origin is {middle[0]:.3f}, {middle[1]:.3f} m off the middle of its footprint")
    biggest = max(h - l for l, h in zip(low, high))
    if not 0.05 < biggest < 60:
        out.append(f"{biggest:.3f} m across: wrong units?")
    for slot, atlas in atlases.items():
        spread = _spread(atlas["density"])
        if baked and spread > density:
            out.append(f"{slot}: texel density varies {spread:.1f}x")
        cells = atlas["cells"]
        twice = sum(1 for n in cells.values() if n > 1)
        if cells and twice / len(cells) > overlap:
            out.append(f"{slot}: {100 * twice / len(cells):.1f}% of its UV area is used twice")
    return out


def _raster(cells: dict, tri: tuple) -> None:
    (ax, ay), (bx, by), (cx, cy) = [(u * _GRID, v * _GRID) for u, v in tri]
    area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
    if area == 0:
        return
    for y in range(math.floor(min(ay, by, cy)), math.ceil(max(ay, by, cy)) + 1):
        for x in range(math.floor(min(ax, bx, cx)), math.ceil(max(ax, bx, cx)) + 1):
            # an irrational-ish sample point keeps shared edges from counting twice
            px, py = x + 0.5017, y + 0.4983
            u = ((bx - px) * (cy - py) - (cx - px) * (by - py)) / area
            v = ((cx - px) * (ay - py) - (ax - px) * (cy - py)) / area
            if u >= 0 and v >= 0 and u + v < 1:
                cells[(x, y)] = cells.get((x, y), 0) + 1


def _spread(density: list[tuple[float, float]]) -> float:
    if not density:
        return 1.0
    density.sort()
    whole = sum(a for _, a in density)
    low = high = None
    run = 0.0
    for value, area in density:
        run += area
        if low is None and run >= whole * 0.1:
            low = value
        if high is None and run >= whole * 0.9:
            high = value
    return high / max(low, 1e-9)


def _sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


if __name__ == "__main__":
    budget = int(sys.argv[sys.argv.index("--triangles") + 1]) if "--triangles" in sys.argv else 0
    found = problems(Path(sys.argv[1]), budget)
    print("\n".join(found) or "ok")
    sys.exit(1 if found else 0)
