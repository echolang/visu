"""Make the `_L1_name`.. levels of a mesh by collapsing edges."""

from __future__ import annotations

try:
    import bpy
except ImportError:  # pragma: no cover
    bpy = None

from . import bake, lod


def make(base, triangles: list[int], collection) -> list:
    """One object per entry of `triangles`, shaded with `base`'s normals so the baked normal
    map still fits."""
    out = []
    for level, count in enumerate(triangles, 1):
        name = lod.lod_node_name(base.name, level)
        obj = bpy.data.objects.new(name, base.data.copy())
        obj.data.name = name
        collection.objects.link(obj)
        bake.thin(obj, count)
        mod = obj.modifiers.new("normals", "DATA_TRANSFER")
        mod.object = base
        mod.use_loop_data = True
        mod.data_types_loops = {"CUSTOM_NORMAL"}
        mod.loop_mapping = "POLYINTERP_NEAREST"
        out.append(obj)
    return out
