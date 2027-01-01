"""Publish a kit: many pieces that stand alone and share a few atlases.

    from visu_io import kit
    kit.publish(sources, Path("assets/cook/rocks/limestone/limestone.glb"), spec, home)

Every source object is one part of the game model, under its own name. Its light mesh gets a fresh
unwrap and the detailed one is baked onto it, each part apart from the rest. `visu_atlas` and
`visu_tris` say what they say for a prop (`bake.py`); a part's origin and place are kept, so a rock may
reach below the ground.

`spec` keys: `size`, `sizes`, `halves`, `compress`, `materials` as in `publish.py`, and

    kinds       {"boulder": {"lods": [triangles, ..], "errors": [millimetres, ..], "cullDistance": metres}}
                by what a part's name begins with, `boulder_03`; without `errors` each part is measured (levels.py)
    extrusion   atlas -> metres the light mesh may lie off the detailed one
"""

from __future__ import annotations

import time
from pathlib import Path
from typing import Any

try:
    import bpy
    import numpy as np
except ImportError:  # pragma: no cover - tests import the package without Blender
    bpy = None
    np = None

from . import bake, check, export, levels as measuring, lods, names
from .publish import _STEMS, _vtex, texels, tiled


def kind_of(part: str, kinds: dict[str, Any]) -> dict[str, Any]:
    """What `kinds` says of a part named `<kind>_<number>`."""
    kind = part.rsplit("_", 1)[0]
    if kind not in kinds:
        raise ValueError(f"part {part}: no kind {kind} in the spec")
    return kinds[kind]


def publish(sources: list, glb_path: Path, spec: dict[str, Any], root: Path) -> list[str]:
    """Bake, thin, export and check; answers what `check` found; paths in `spec` are from `root`."""
    folder, clock = glb_path.parent, time.time()
    folder.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    work = bpy.data.collections.new("publish")
    scene.collection.children.link(work)
    atlases: dict[str, list] = {}
    for obj in sorted(sources, key=lambda o: o.name):
        kind_of(obj.name, spec["kinds"])
        high = bake.realise(obj, obj.name + "_high", work)
        low = bake.realise(obj, obj.name + "_low", work, int(obj["visu_tris"]))
        obj.hide_render = True
        _unwrap(low)
        atlases.setdefault(obj["visu_atlas"], []).append((obj.name, high, low))
    for obj in sources:
        obj.name += "_source"
    materials, parts, meshes, wanted = {}, [], [], set()
    for atlas, rows in atlases.items():
        if atlas == glb_path.stem:
            raise ValueError(f"atlas {atlas} has the model's own name: rename it")
        size, sizes = texels(spec, atlas)
        highs, lows = [h for _, h, _ in rows], [low for _, _, low in rows]
        metres = bake.pack(lows, size)
        for obj in work.objects:
            obj.hide_render = obj not in highs
        reach = float(spec.get("extrusion", {}).get(atlas, 0.03))
        apart = 2.0 + max(max(o.dimensions) for o in highs)
        maps = bake.bake_atlas(highs, lows, sizes, extrusion=reach, apart=apart)
        look = {"roughnessFactor": 1.0, "metallicFactor": 0.0}
        for role, px in maps.items():
            if role == "metal":
                continue
            stem = f"{atlas}_{_STEMS[role]}"
            bake.save(folder / f"{stem}.png", bake.fill(px), srgb=role == "albedo", normal=role == "normal")
            _vtex(folder / f"{stem}.vtex", role != "albedo", spec)
            look[role] = stem
        for key, value in spec.get("materials", {}).get(atlas, {}).items():
            if key == "detail" and isinstance(value, dict):
                look.update(tiled(folder, atlas, value, metres, spec, root))
            else:
                look[key] = value
        materials[atlas] = look
        slot = bpy.data.materials.new(atlas)
        for name, _, low in rows:
            low.data.uv_layers.remove(low.data.uv_layers[bake.METRE_UV])
            low.data.materials.clear()
            low.data.materials.append(slot)
            low.data.polygons.foreach_set("material_index", [0] * len(low.data.polygons))
            low.name = low.data.name = name
            said = kind_of(name, spec["kinds"])
            levels = lods.make(low, said["lods"], work)
            _thinned(name, levels, said["lods"])
            meshes += [low, *levels]
            if levels and "errors" not in said:
                wanted.add(name)
            parts.append({"name": name, "slots": {atlas: atlas}, "error": said.get("errors", []), "cullDistance": said.get("cullDistance", 0)})
        print(f"kit: {atlas}: {len(rows)} parts, {metres:.1f} m a tile, {size / metres:.0f} texels a metre ({time.time() - clock:.0f} s)", flush=True)
    for obj in meshes:
        obj.hide_render = False
    export.write_glb(bpy.context, meshes, glb_path)
    export.write_asset(glb_path, export.assembly_for_parts(glb_path.stem, names.folder_id(glb_path), parts), materials, {})
    if measuring.fill(parts, wanted, glb_path):
        export.write_asset(glb_path, export.assembly_for_parts(glb_path.stem, names.folder_id(glb_path), parts), materials, {})
    return check.problems(glb_path, density=2.6, centred=False, grounded=False, slivers=0.015)


def _thinned(part: str, levels: list, wanted: list[int]) -> None:
    """Refuse a level far over its count: loose triangles cannot be collapsed, and a far level that
    kept them all costs as much as the near one."""
    for obj, count in zip(levels, wanted):
        have = bake.triangle_count(obj.data)
        if have > count * 2 + 20:
            raise ValueError(f"part {part}: a level of {count} triangles kept {have}; weld its source")


def _unwrap(low) -> None:
    """A fresh map of `low` in metres; the scan's own no longer fits a thinned mesh."""
    layers = low.data.uv_layers
    for name in [x.name for x in layers]:
        layers.remove(layers[name])
    layers.active = layers.new(name=bake.METRE_UV)
    bpy.ops.object.select_all(action="DESELECT")
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.0, area_weight=0.4, scale_to_bounds=False)
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    area = sum(p.area for p in low.data.polygons)
    scale = (area / max(bake._uv_area(low.data, bake.METRE_UV), 1e-12)) ** 0.5
    uv = np.empty(len(low.data.loops) * 2, np.float32)
    layer = low.data.uv_layers[bake.METRE_UV]
    layer.data.foreach_get("uv", uv)
    layer.data.foreach_set("uv", uv * scale)
