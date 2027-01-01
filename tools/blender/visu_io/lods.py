"""Make the `_L1_name`.. levels of a mesh by collapsing edges."""

from __future__ import annotations

try:
    import bpy
except ImportError:  # pragma: no cover
    bpy = None

from . import bake, lod


# The fewest triangles a closed part still looks like itself with: those of a box.
PART_LEAST = 12


def make(base, triangles: list[int], collection, apart: bool = False) -> list:
    """One object per entry of `triangles`, shaded with `base`'s normals so the baked normal
    map still fits. `apart` thins each loose part by itself: what is built of boards or stones
    tears when all of it is collapsed as one."""
    out = []
    for level, count in enumerate(triangles, 1):
        name = lod.lod_node_name(base.name, level)
        obj = bpy.data.objects.new(name, base.data.copy())
        obj.data.name = name
        collection.objects.link(obj)
        if apart:
            _thin_apart(obj, count, collection)
        else:
            bake.thin(obj, count)
        mod = obj.modifiers.new("normals", "DATA_TRANSFER")
        mod.object = base
        mod.use_loop_data = True
        mod.data_types_loops = {"CUSTOM_NORMAL"}
        mod.loop_mapping = "POLYINTERP_NEAREST"
        out.append(obj)
    return out


def _thin_apart(obj, triangles: int, collection) -> None:
    """Share `triangles` out among the loose parts of `obj` by their surface, never fewer than a box has;
    the smallest parts go when there is not enough for all."""
    import bmesh

    whole = bmesh.new()
    whole.from_mesh(obj.data)
    whole.faces.ensure_lookup_table()
    parts, seen = [], set()
    for face in whole.faces:
        if face.index in seen:
            continue
        seen.add(face.index)
        part, open_ = [], [face]
        while open_:
            f = open_.pop()
            part.append(f.index)
            for v in f.verts:
                for g in v.link_faces:
                    if g.index not in seen:
                        seen.add(g.index)
                        open_.append(g)
        parts.append((sum(whole.faces[i].calc_area() for i in part), part))
    whole.free()
    parts.sort(key=lambda p: -p[0])
    parts = parts[: max(1, triangles // PART_LEAST)]
    total = sum(area for area, _ in parts)
    spare = max(0, triangles - PART_LEAST * len(parts))
    meshes = []
    for area, part in parts:
        keep = set(part)
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
        mesh = bpy.data.meshes.new("part")
        for material in obj.data.materials:
            mesh.materials.append(material)
        bm.to_mesh(mesh)
        bm.free()
        one = bpy.data.objects.new("part", mesh)
        collection.objects.link(one)
        bake.thin(one, PART_LEAST + int(spare * area / total))
        meshes.append(one)
    joined = bmesh.new()
    for one in meshes:
        joined.from_mesh(one.data)
        mesh = one.data
        bpy.data.objects.remove(one)
        bpy.data.meshes.remove(mesh)
    joined.to_mesh(obj.data)
    joined.free()
