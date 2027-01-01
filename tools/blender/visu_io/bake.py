"""Bake detailed source meshes into one light mesh and a few texture atlases.

A source object says where it goes with custom properties:

  visu_atlas   the atlas (texture set) it is baked into
  visu_tris    triangles its light mesh may have; 0 keeps the mesh as it is

and carries a UV map named `uv` in metres. Packing that map without stretching gives every
surface the same texel density, and tells how many times a tiling detail map has to repeat.
A source material may name the exported one with `visu_material`, so several looks that differ
only in colour share one `.vmat`.
"""

from __future__ import annotations

import struct
import zlib
from pathlib import Path

try:
    import bmesh
    import bpy
    import numpy as np
except ImportError:  # pragma: no cover - tests import the package without Blender
    bmesh = None
    bpy = None
    np = None

METRE_UV = "uv"
ATLAS_UV = "atlas"

# map role -> (Principled socket or None, samples, linear)
_EMITTED = {"albedo": "Base Color", "rough": "Roughness", "metal": "Metallic"}
_SAMPLES = {"albedo": 16, "rough": 8, "metal": 4, "normal": 16, "ao": 64}


def realise(obj, name: str, collection, triangles: int = 0):
    """`obj` with its modifiers applied, thinned to `triangles`, as a new object."""
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), depsgraph=graph)
    mesh.transform(obj.matrix_world)
    mesh.name = name
    out = bpy.data.objects.new(name, mesh)
    collection.objects.link(out)
    if triangles:
        thin(out, triangles)
    return out


def triangle_count(mesh) -> int:
    return sum(p.loop_total - 2 for p in mesh.polygons)


def thin(obj, triangles: int) -> None:
    """Collapse `obj` to about `triangles`. Where its faces are knotted no edge collapses, so what
    stays far over is welded, coarser each time, and collapsed again."""
    _collapse(obj, triangles)
    for coarse in (0.01, 0.02, 0.04):
        if triangle_count(obj.data) <= triangles * 1.5 + 10:
            return
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=max(obj.dimensions) * coarse)
        bm.to_mesh(obj.data)
        bm.free()
        _collapse(obj, triangles)


def _collapse(obj, triangles: int) -> None:
    have = triangle_count(obj.data)
    if have <= triangles:
        return
    mod = obj.modifiers.new("thin", "DECIMATE")
    mod.ratio = triangles / have
    mod.use_collapse_triangulate = True
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), depsgraph=graph)
    obj.modifiers.remove(mod)
    old, obj.data = obj.data, mesh
    name = old.name
    bpy.data.meshes.remove(old)
    mesh.name = name
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))


def pack(objects: list, pixels: int, margin: int = 6) -> float:
    """Pack the metre UVs of `objects` into one shared square. Answers metres per UV unit."""
    for obj in objects:
        layers = obj.data.uv_layers
        layer = layers.get(ATLAS_UV) or layers.new(name=ATLAS_UV)
        uv = np.empty(len(obj.data.loops) * 2, np.float32)
        layers[METRE_UV].data.foreach_get("uv", uv)
        layer.data.foreach_set("uv", uv)
        layers.active = layer
        layer.active_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(
        rotate=True, rotate_method="CARDINAL", scale=True, margin_method="FRACTION",
        margin=margin / pixels, shape_method="CONCAVE",
    )
    bpy.ops.object.mode_set(mode="OBJECT")
    metres, packed = 0.0, 0.0
    for obj in objects:
        metres += _uv_area(obj.data, METRE_UV)
        packed += _uv_area(obj.data, ATLAS_UV)
    return float((metres / packed) ** 0.5)


def _uv_area(mesh, layer: str) -> float:
    mesh.calc_loop_triangles()
    tris = np.empty(len(mesh.loop_triangles) * 3, np.int32)
    mesh.loop_triangles.foreach_get("loops", tris)
    uv = np.empty(len(mesh.loops) * 2, np.float32)
    mesh.uv_layers[layer].data.foreach_get("uv", uv)
    p = uv.reshape(-1, 2)[tris].reshape(-1, 3, 2)
    a, b = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    return float(np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]).sum() / 2)


def bake_atlas(sources: list, lights: list, sizes: dict[str, int], extrusion: float = 0.006, others: list = (), apart: float = 0.0) -> dict:
    """Bake `sources` onto `lights` (paired). Answers role -> float array, rows bottom up.

    Colour, roughness, metal and normal are baked with the pairs pulled apart, so a ray never
    lands on a neighbour. Occlusion is baked in place, among `others` and over a floor; with `apart`,
    every map is baked with the pairs that many metres from each other, for parts that stand alone.
    """
    out = {}
    pairs = list(zip(sources, lights))
    for role, size in sizes.items():
        lone = role != "ao"
        _spread(pairs, apart or (6.0 if lone else 0.0))
        for o in others:
            o.hide_render = lone
        out[role] = _bake(role, size, sources, lights, extrusion)
        _spread(pairs, 0.0)
    _drop_misses(out)
    return out


def _drop_misses(maps: dict) -> None:
    """A texel whose ray met nothing comes back black but covered. No normal is black, so that
    map tells which they are; `fill` then grows their neighbours into them."""
    if "normal" not in maps:
        return
    hit = (maps["normal"][..., 3] > 0.5) & (maps["normal"][..., :3].max(-1) > 0.05)
    for px in maps.values():
        step = hit.shape[0] // px.shape[0]
        px[..., 3] *= hit[::step, ::step]


def _spread(pairs: list, step: float) -> None:
    for i, pair in enumerate(pairs):
        for obj in pair:
            obj.location.x = i * step


def _bake(role: str, size: int, sources: list, lights: list, extrusion: float):
    scene = bpy.context.scene
    scene.cycles.samples = _SAMPLES[role]
    image = bpy.data.images.new(f"bake_{role}", size, size, alpha=True, float_buffer=True, is_data=True)
    image.pixels.foreach_set(np.zeros(size * size * 4, np.float32))
    target = bpy.data.materials.new("bake_target")
    target.use_nodes = True
    node = target.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = image
    target.node_tree.nodes.active = node

    # one light mesh to bake onto: joining keeps the packed UVs
    copies = []
    for low in lights:
        c = low.copy()
        c.data = low.data.copy()
        c.hide_render = False
        c.data.materials.clear()
        c.data.materials.append(target)
        c.data.polygons.foreach_set("material_index", [0] * len(c.data.polygons))
        scene.collection.objects.link(c)
        copies.append(c)
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    for c in copies:
        c.select_set(True)
    bpy.context.view_layer.objects.active = copies[0]
    if len(copies) > 1:
        bpy.ops.object.join()
    onto = bpy.context.view_layer.objects.active
    onto.data.uv_layers.active = onto.data.uv_layers[ATLAS_UV]
    onto.data.uv_layers[ATLAS_UV].active_render = True

    restore = []
    kind = {"normal": "NORMAL", "ao": "AO"}.get(role, "EMIT")
    if kind == "EMIT":
        seen = {s.material for o in sources for s in o.material_slots if s.material}
        restore = [_emit(m, _EMITTED[role]) for m in seen]
    for s in sources:
        s.select_set(True)
    bpy.context.view_layer.objects.active = onto
    bpy.ops.object.bake(
        type=kind, use_selected_to_active=True, cage_extrusion=extrusion, max_ray_distance=extrusion * 2.5,
        margin=0, use_clear=False, target="IMAGE_TEXTURES", normal_space="TANGENT",
    )
    for undo in restore:
        undo()
    px = np.empty(size * size * 4, np.float32)
    image.pixels.foreach_get(px)
    bpy.data.objects.remove(onto)
    bpy.data.materials.remove(target)
    bpy.data.images.remove(image)
    return px.reshape(size, size, 4)


def _emit(mat, socket: str):
    """Send one Principled input straight to the output, so a bake reads it unlit."""
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    output = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
    emission = tree.nodes.new("ShaderNodeEmission")
    source = bsdf.inputs[socket]
    if source.links:
        tree.links.new(source.links[0].from_socket, emission.inputs[0])
    else:
        v = source.default_value
        emission.inputs[0].default_value = tuple(v) if hasattr(v, "__len__") else (v, v, v, 1)
    tree.links.new(emission.outputs[0], output.inputs["Surface"])

    def undo():
        tree.nodes.remove(emission)
        tree.links.new(bsdf.outputs[0], output.inputs["Surface"])

    return undo


def fill(px):
    """Grow what was baked into the empty texels, coarse to fine, so no mip reads a gap."""
    colour, mask = px[..., :3] * (px[..., 3:] > 0.5), (px[..., 3:] > 0.5).astype(np.float32)
    levels = [(colour, mask)]
    while levels[-1][0].shape[0] > 1:
        c, m = levels[-1]
        c4 = c[0::2, 0::2] + c[1::2, 0::2] + c[0::2, 1::2] + c[1::2, 1::2]
        m4 = m[0::2, 0::2] + m[1::2, 0::2] + m[0::2, 1::2] + m[1::2, 1::2]
        full = np.maximum(m4, 1e-6)
        levels.append((np.where(m4 > 0, c4 / full, 0), (m4 > 0).astype(np.float32)))
    below = levels[-1][0]
    for c, m in reversed(levels[:-1]):
        up = below.repeat(2, 0).repeat(2, 1)
        below = np.where(m > 0, c, up)
    return below


def save(path: Path, rgb, srgb: bool = False, normal: bool = False, alpha=None) -> None:
    """Write linear floats, rows bottom up, as an 8 bit PNG; `alpha` is stored as it is."""
    x = np.asarray(rgb, np.float32)
    if normal:
        n = x * 2 - 1
        n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)
        x = n * 0.5 + 0.5
    x = np.clip(x, 0, 1)
    if srgb:
        x = np.where(x <= 0.0031308, x * 12.92, 1.055 * np.maximum(x, 1e-8) ** (1 / 2.4) - 0.055)
    if alpha is not None:
        x = np.dstack([x, np.clip(alpha, 0, 1)])
    b = (x[::-1] * 255 + 0.5).astype(np.uint8)
    h, w, channels = b.shape
    raw = np.concatenate([np.zeros((h, 1), np.uint8), b.reshape(h, -1)], 1).tobytes()
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6 if channels == 4 else 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    )


def load(path: Path):
    """An image file as floats as stored, rows bottom up."""
    image = bpy.data.images.load(str(path))
    image.colorspace_settings.name = "Non-Color"
    w, h = image.size
    px = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(px)
    bpy.data.images.remove(image)
    return px.reshape(h, w, 4)[..., :3]


def shrink(px, size: int):
    while px.shape[0] >= size * 2:
        px = (px[0::2, 0::2] + px[1::2, 0::2] + px[0::2, 1::2] + px[1::2, 1::2]) / 4
    return px


def detail(normal: Path, cavity: Path | None, size: int, relief: float = 1.0):
    """The close-up tile a `.vmat` names as `detail`: normal xy in rg, cavity round 0.5 in b.

    Both average out to flat, so the layer fades into the maps under it with distance.
    """
    n = shrink(load(normal), size)[..., :3] * 2 - 1
    xy = (n[..., :2] - n[..., :2].mean((0, 1))) * relief
    b = np.full(n.shape[:2], 0.5, np.float32)
    if cavity is not None:
        c = shrink(load(cavity), size).mean(-1)
        c = c - c.mean()
        b = 0.5 + np.clip(c / max(1e-4, 3 * c.std()), -1, 1) * 0.22
        b += 0.5 - b.mean()
    return np.dstack([xy * 0.5 + 0.5, b])
