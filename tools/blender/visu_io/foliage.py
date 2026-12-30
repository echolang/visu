"""Publish a tree: cut-out cards near, pictures of itself or one closed shell far.

    from visu_io import foliage
    foliage.publish(Path("assets/cook/foliage/cypress/cypress.glb"), spec)

A tree is not baked like a prop: its cards share one small picture of a few sprays, and its
levels are authored, not collapsed. The open `.blend` holds three collections:

  sprays   leaf geometry laid flat, x right, y up, +z to the viewer, one unit tall and as wide as the
           atlas is against its height. Seen from above it is the card atlas: colour, alpha, normal.
  shells   optional. Closed high-detail surfaces of revolution whose `uv` is their place in the far
           atlas, each named by the `visu_source` collection of dense foliage baked onto it.
  game     the meshes that ship, named `part`, `_L1_part`, .. Their slots are `<name>_spray`,
           `<name>_far` for what shows the shells, and any material with pictures of its own on Base
           Color and Normal: a bark that tiles. Those are written out as they are.

A part whose spec says `cell` ends in an impostor (`impostor.py`): its nearest level photographed
from all round, `cell` texels a picture, on a square added to its last level. What the recipe put in
that level is `<name>_shade`, a plain solid that only casts the shadow.

The `errors` of a plant are judged by eye: `levels.py` cannot tell them, a leaf that lies elsewhere counts as a change.

`spec` keys: `cards` (texels, or [wide, tall]) and `far` (texels), `parts` {name: {"errors": [millimetres, ..], "cell": texels, "cullDistance": metres, "sway": share}}, `materials` ({material:
.vmat keys}), `depth` (how much the baked occlusion darkens the far colour, 0 to 1),
`cardMip` ("max" keeps thin sprays from fading with distance; "box" keeps the holes of full ones, whose
leaves would close into one blade under "max"; "coverage" keeps as much of a spray over the cutoff at
every distance as up close).
"""

from __future__ import annotations

import re
from pathlib import Path
from typing import Any

try:
    import bpy
    import numpy as np
except ImportError:  # pragma: no cover - tests import the package without Blender
    bpy = None
    np = None

from . import bake, check, export, impostor, names

PICTURES = 8     # along each side of an impostor's atlas
CUTOFF = 0.5     # of a spray's mask, unless its material says another


def publish(glb_path: Path, spec: dict[str, Any]) -> list[str]:
    folder, name = glb_path.parent, glb_path.stem
    folder.mkdir(parents=True, exist_ok=True)
    spray, far = f"{name}_spray", f"{name}_far"
    colour, alpha, normal = cards(bpy.data.collections["sprays"], spec.get("cards", 1024))
    _write(folder, spray, colour, normal)
    bake.save(folder / f"{spray}_alpha.png", np.repeat(alpha[..., None], 3, -1))
    mask = {"srgb": False, "mip": spec.get("cardMip", "max"), "format": "compressed"}
    if mask["mip"] == "coverage":
        mask["cutoff"] = spec.get("materials", {}).get(spray, {}).get("alphaCutoff", CUTOFF)
    _vtex(folder / f"{spray}_alpha.vtex", mask)
    game = {o.name: o for o in bpy.data.collections["game"].objects}
    solid = own_pictures(game.values(), folder)
    if "shells" in bpy.data.collections:
        colour, normal = shells(bpy.data.collections["shells"], int(spec.get("far", 1024)), float(spec.get("depth", 0.5)))
        _write(folder, far, colour, normal)
        solid.append(far)
    looks = {stem: {"albedo": folder / f"{stem}_albedo.png", "normal": folder / f"{stem}_normal.png"} for stem in [spray, *solid]}
    looks[spray]["alpha"] = folder / f"{spray}_alpha.png"
    cards_of = {}
    for part, said in spec["parts"].items():
        if "cell" not in said:
            continue
        cards_of[part] = f"{name}_{part}"
        middle, reach = impostor.shoot([game[part]], cards_of[part], folder, looks, PICTURES, said["cell"], float(spec.get("depth", 0.5)))
        _vtex(folder / f"{cards_of[part]}_albedo.vtex", {"format": "compressed"})
        _vtex(folder / f"{cards_of[part]}_normal.vtex", {"srgb": False, "format": "compressed"})
        _add(game[f"_L{len(said['errors'])}_{part}"], impostor.card(f"{part}_card", middle, reach, bpy.data.materials.new(cards_of[part])))

    objects = list(bpy.data.collections["game"].objects)
    for obj in bpy.data.objects:
        obj.hide_render = obj not in objects
    export.write_glb(bpy.context, objects, glb_path)
    maps = lambda stem: {"albedo": f"{stem}_albedo", "normal": f"{stem}_normal"}
    materials = {
        spray: {**maps(spray), "alpha": f"{spray}_alpha", "alphaCutoff": CUTOFF, "backfaceCull": False, "roughnessFactor": 0.75, "leaf": True},
    }
    for stem in solid:
        materials[stem] = {**maps(stem), "roughnessFactor": 0.85, "leaf": True} if stem == far else {**maps(stem), "roughnessFactor": 0.9}
    if cards_of:
        materials[f"{name}_shade"] = {"shadowOnly": True}
    for stem in cards_of.values():
        materials[stem] = {**maps(stem), "alphaCutoff": 0.45, "impostor": PICTURES, "shadow": False, "roughnessFactor": 0.8, "leaf": True}
    for stem, keys in spec.get("materials", {}).items():
        materials[stem].update(keys)
    used = {part: {m.name for o in objects if o.name == part or re.fullmatch(rf"_L\d+_{re.escape(part)}", o.name) for m in o.data.materials} for part in spec["parts"]}
    parts = [
        {"name": part, "slots": {m: m for m in materials if m in used[part]}, "error": said["errors"], "cullDistance": said.get("cullDistance", 0), "sway": said.get("sway", 0)}
        for part, said in spec["parts"].items()
    ]
    export.write_asset(glb_path, export.assembly_for_parts(name, names.folder_id(glb_path), parts), materials, {})
    return check.problems(glb_path, baked=False, centred=False)


def own_pictures(objects, folder: Path) -> list[str]:
    """Write the maps of every material that brings its own pictures; answers their names."""
    out = []
    for mat in {m.name: m for o in objects for m in o.data.materials}.values():
        bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if mat.use_nodes else None
        if not bsdf or not bsdf.inputs["Base Color"].links or not bsdf.inputs["Normal"].links:
            continue
        colour = bsdf.inputs["Base Color"].links[0].from_node.image
        normal = bsdf.inputs["Normal"].links[0].from_node.inputs["Color"].links[0].from_node.image
        bake.save(folder / f"{mat.name}_albedo.png", _stored(colour))
        bake.save(folder / f"{mat.name}_normal.png", _stored(normal), normal=True)
        _vtex(folder / f"{mat.name}_albedo.vtex", {"format": "compressed"})
        _vtex(folder / f"{mat.name}_normal.vtex", {"srgb": False, "format": "compressed"})
        out.append(mat.name)
    return out


def _stored(image):
    """An image's values as they are stored, rows bottom up."""
    px = np.empty(image.size[0] * image.size[1] * 4, np.float32)
    image.pixels.foreach_get(px)
    return px.reshape(image.size[1], image.size[0], 4)[..., :3]


def _add(level, square) -> None:
    """`square` into the mesh `level`."""
    square.data.uv_layers[0].name = level.data.uv_layers[0].name
    bpy.context.scene.collection.objects.link(square)
    bpy.ops.object.select_all(action="DESELECT")
    square.select_set(True)
    level.select_set(True)
    bpy.context.view_layer.objects.active = level
    bpy.ops.object.join()


def _write(folder: Path, stem: str, colour, normal) -> None:
    bake.save(folder / f"{stem}_albedo.png", colour, srgb=True)
    bake.save(folder / f"{stem}_normal.png", normal, normal=True)
    _vtex(folder / f"{stem}_albedo.vtex", {"format": "compressed"})
    _vtex(folder / f"{stem}_normal.vtex", {"srgb": False, "format": "compressed"})


def _vtex(path: Path, data: dict[str, Any]) -> None:
    import json

    path.write_text(json.dumps(data, indent=4) + "\n")


def cards(collection, size):
    """`collection` seen from above, `size` texels or (wide, tall): linear colour, alpha, normal."""
    wide, tall = (size, size) if isinstance(size, int) else size
    scene = bpy.context.scene
    objects = list(collection.objects)
    for obj in bpy.data.objects:
        obj.hide_render = obj not in objects
    data = bpy.data.cameras.new("cards")
    data.type, data.ortho_scale = "ORTHO", max(wide / tall, 1.0)
    camera = bpy.data.objects.new("cards", data)
    camera.location = (0.5 * wide / tall, 0.5, 5.0)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x, scene.render.resolution_y = wide, tall
    scene.render.film_transparent = True
    scene.cycles.samples = 32
    scene.cycles.use_denoising = False
    scene.view_settings.view_transform = "Raw"
    seen = {s.material for o in objects for s in o.material_slots if s.material}
    undo = [bake._emit(m, "Base Color") for m in seen]
    colour = _shot(scene, wide, tall)
    for back in undo:
        back()
    undo = [_emit_normal(m) for m in seen]
    normal = _shot(scene, wide, tall)
    for back in undo:
        back()
    bpy.data.objects.remove(camera)
    alpha = colour[..., 3]
    # what a render leaves is premultiplied
    straight = lambda px: np.dstack([px[..., :3] / np.maximum(px[..., 3:], 1e-4), px[..., 3] > 0.35])
    return bake.fill(straight(colour)), alpha, bake.fill(straight(normal))


def _shot(scene, wide: int, tall: int):
    path = Path(bpy.app.tempdir) / "cards.exr"
    scene.render.image_settings.file_format = "OPEN_EXR"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "32"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(str(path))
    px = np.empty(wide * tall * 4, np.float32)
    image.pixels.foreach_get(px)
    bpy.data.images.remove(image)
    return px.reshape(tall, wide, 4)


def _emit_normal(mat):
    """Send the world normal to the output as a colour."""
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    output = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
    geometry = tree.nodes.new("ShaderNodeNewGeometry")
    scaled = tree.nodes.new("ShaderNodeVectorMath")
    scaled.operation = "MULTIPLY_ADD"
    scaled.inputs[1].default_value = scaled.inputs[2].default_value = (0.5, 0.5, 0.5)
    emission = tree.nodes.new("ShaderNodeEmission")
    tree.links.new(geometry.outputs["Normal"], scaled.inputs[0])
    tree.links.new(scaled.outputs[0], emission.inputs[0])
    tree.links.new(emission.outputs[0], output.inputs["Surface"])

    def undo():
        for node in (geometry, scaled, emission):
            tree.nodes.remove(node)
        tree.links.new(bsdf.outputs[0], output.inputs["Surface"])

    return undo


def _joined(collection) -> list:
    """The collection as one mesh a material, colour attribute `tone` kept. A bake starts anew for
    every object it reads, and a tree is thousands of copies of a few plumes."""
    read = {}
    for mesh in {o.data for o in collection.objects}:
        co, loops = np.empty(len(mesh.vertices) * 3, np.float32), np.empty(len(mesh.loops), np.int32)
        mesh.vertices.foreach_get("co", co)
        mesh.loops.foreach_get("vertex_index", loops)
        sizes = np.empty(len(mesh.polygons), np.int32)
        mesh.polygons.foreach_get("loop_total", sizes)
        tone = np.full(len(mesh.vertices) * 4, 0.3, np.float32)
        if "tone" in mesh.color_attributes:
            mesh.color_attributes["tone"].data.foreach_get("color", tone)
        read[mesh.name] = np.c_[co.reshape(-1, 3), np.ones(len(mesh.vertices))], loops, sizes, tone
    out = []
    bpy.context.view_layer.update()
    for material in {o.data.materials[0] for o in collection.objects}:
        parts, base = [], 0
        for obj in collection.objects:
            if obj.data.materials[0] == material:
                co, loops, sizes, tone = read[obj.data.name]
                parts.append(((co @ np.array(obj.matrix_world).T)[:, :3], loops + base, sizes, tone))
                base += len(co)
        co, loops, sizes, tone = (np.concatenate(x) for x in zip(*parts))
        mesh = bpy.data.meshes.new("dense")
        mesh.vertices.add(len(co))
        mesh.vertices.foreach_set("co", co.astype(np.float32).ravel())
        mesh.loops.add(len(loops))
        mesh.loops.foreach_set("vertex_index", loops.astype(np.int32))
        mesh.polygons.add(len(sizes))
        mesh.polygons.foreach_set("loop_start", np.concatenate([[0], np.cumsum(sizes)[:-1]]).astype(np.int32))
        mesh.update(calc_edges=True)
        mesh.color_attributes.new("tone", "FLOAT_COLOR", "POINT").data.foreach_set("color", tone)
        mesh.materials.append(material)
        obj = bpy.data.objects.new("dense", mesh)
        bpy.context.scene.collection.objects.link(obj)
        out.append(obj)
    return out


def shells(collection, size: int, depth: float):
    """Every shell's foliage in one atlas: linear colour darkened by its own occlusion, normal."""
    whole = {}
    for shell in collection.objects:
        sources = _joined(bpy.data.collections[shell["visu_source"]])
        for obj in bpy.data.objects:
            obj.hide_render = obj not in sources
        layer = shell.data.uv_layers.active
        layer.name = bake.ATLAS_UV
        reach = float(shell.get("visu_reach", 0.4))
        for role in ("albedo", "normal", "ao"):
            px = bake._bake(role, size, sources, [shell], reach)
            if role in whole:
                whole[role] = np.where(px[..., 3:] > 0.5, px, whole[role])
            else:
                whole[role] = px
        for obj in sources:
            bpy.data.meshes.remove(obj.data)
    bake._drop_misses(whole)
    colour, normal, shade = (bake.fill(whole[k]) for k in ("albedo", "normal", "ao"))
    return colour * (1 - depth + depth * shade), normal
