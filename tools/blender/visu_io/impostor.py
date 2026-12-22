"""Photograph a model from all round into one atlas, for a far level of two triangles.

    from visu_io import impostor
    card = impostor.shoot(objects, "oak_01", folder, pictures=8, cell=256, depth=0.35)

The atlas holds `pictures` x `pictures` views from the hemisphere over the model, laid out as an
octahedron unfolded with the model's up at the middle. Each is the square round the ball the model
fits in, seen without perspective. Two maps come out: `<name>_albedo`, linear colour darkened by its
own occlusion with cover in alpha, and `<name>_normal`, the normal in the model's frame with the
height toward the viewer in alpha. `visu/impostor.glsl` reads them back and must agree on every axis.

Directions here are the game's: x right, y up, z toward the viewer. Blender's are (x, -z, y).
"""

from __future__ import annotations

import math
from pathlib import Path

try:
    import bpy
    import numpy as np
except ImportError:  # pragma: no cover - tests import the package without Blender
    bpy = None
    np = None

from . import bake


def direction(i: int, j: int, n: int) -> tuple[float, float, float]:
    """Where picture column `i`, row `j` of `n` is taken from, in the game's frame."""
    a, b = i / (n - 1) * 2 - 1, j / (n - 1) * 2 - 1
    x, z = (a + b) / 2, (a - b) / 2
    y = 1 - abs(x) - abs(z)
    size = math.sqrt(x * x + y * y + z * z)
    return x / size, y / size, z / size


def axes(d) -> tuple[tuple, tuple]:
    """The picture's right and up."""
    x, y, z = d
    if y > 0.9999:
        right = (1.0, 0.0, 0.0)
    else:
        size = math.hypot(x, z)
        right = (z / size, 0.0, -x / size)
    up = (
        d[1] * right[2] - d[2] * right[1],
        d[2] * right[0] - d[0] * right[2],
        d[0] * right[1] - d[1] * right[0],
    )
    return right, up


def ball(objects) -> tuple:
    """Middle and reach of the ball round the objects' box, in Blender's frame."""
    points = []
    for obj in objects:
        co = np.empty(len(obj.data.vertices) * 3, np.float32)
        obj.data.vertices.foreach_get("co", co)
        points.append(co.reshape(-1, 3))
    p = np.concatenate(points)
    middle = (p.min(0) + p.max(0)) / 2
    return middle, float(np.linalg.norm(p - middle, axis=1).max()) * 1.02


def shoot(objects, name: str, folder: Path, looks: dict, pictures: int = 8, cell: int = 256, depth: float = 0.35):
    """Write the two maps. `looks` says for each material name the images of its near look:
    `albedo`, `normal`, and `alpha` or None. Answers the ball the card has to stand for."""
    from mathutils import Matrix, Vector

    scene = bpy.context.scene
    middle, reach = ball(objects)
    # game to Blender
    turn = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]], float)
    stage = bpy.data.collections.new("impostor")
    scene.collection.children.link(stage)
    frames = {}
    for j in range(pictures):
        for i in range(pictures):
            d = direction(i, j, pictures)
            right, up = axes(d)
            view = np.array([turn @ np.array(v) for v in (right, up, d)])
            frames[i, j] = view
            at = np.array([(i + 0.5) * 2 * reach, (pictures - j - 0.5) * 2 * reach, 0.0]) - view @ middle
            for obj in objects:
                o = bpy.data.objects.new("shot", obj.data)
                o.matrix_world = Matrix([[*view[k], at[k]] for k in range(3)] + [[0, 0, 0, 1]])
                stage.objects.link(o)
    hidden = {o: o.hide_render for o in bpy.data.objects if o.name not in stage.objects}
    for o in hidden:
        o.hide_render = True
    data = bpy.data.cameras.new("impostor")
    data.type, data.ortho_scale = "ORTHO", pictures * 2 * reach
    data.clip_end = reach * 8
    camera = bpy.data.objects.new("impostor", data)
    camera.location = (pictures * reach, pictures * reach, reach * 4)
    stage.objects.link(camera)
    scene.camera = camera
    size = pictures * cell
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.film_transparent = True
    scene.cycles.use_denoising = False
    scene.cycles.transparent_max_bounces = 64
    scene.view_settings.view_transform = "Raw"

    slots = {m.name: m for o in objects for m in o.data.materials}
    shots = {}
    for role, samples in (("albedo", 48), ("normal", 16), ("height", 16)):
        scene.cycles.samples = samples
        undo = [_look(m, looks[n], role, reach, depth) for n, m in slots.items()]
        shots[role] = _straight(_render(scene, size))
        for back in undo:
            back()

    cover = shots["albedo"][..., 3]
    normal = shots["normal"][..., :3] * 2 - 1
    for (i, j), view in frames.items():
        rows = slice((pictures - 1 - j) * cell, (pictures - j) * cell)
        columns = slice(i * cell, (i + 1) * cell)
        # what the camera saw, back to the model and from Blender's frame to the game's
        normal[rows, columns] = normal[rows, columns] @ (view @ turn)
    solid = lambda px: bake.fill(np.dstack([px, cover]))
    height = solid(np.repeat(shots["height"][..., :1], 3, -1))[..., :1]
    bake.save(folder / f"{name}_albedo.png", solid(shots["albedo"][..., :3]), srgb=True, alpha=cover)
    bake.save(folder / f"{name}_normal.png", solid(normal * 0.5 + 0.5), normal=True, alpha=height[..., 0])

    for o in list(stage.objects):
        bpy.data.objects.remove(o)
    bpy.data.collections.remove(stage)
    bpy.data.cameras.remove(data)
    for o, was in hidden.items():
        o.hide_render = was
    return middle, reach


def card(name: str, middle, reach: float, material):
    """The square that stands for the model: its corners say where the ball is and how large."""
    from mathutils import Vector

    corners = ((-1, -1), (1, -1), (1, 1), (-1, 1))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([Vector(middle) + Vector((x * reach, 0, z * reach)) for x, z in corners], [], [(0, 1, 2), (0, 2, 3)])
    layer = mesh.uv_layers.new(name="uv")
    for loop in mesh.loops:
        x, z = corners[loop.vertex_index]
        # glTF counts v down, so the game reads this back upside down
        layer.data[loop.index].uv = (x * 0.5 + 0.5, 0.5 - z * 0.5)
    mesh.materials.append(material)
    obj = bpy.data.objects.new(name, mesh)
    return obj


def _render(scene, size: int):
    path = Path(bpy.app.tempdir) / "impostor.exr"
    scene.render.image_settings.file_format = "OPEN_EXR"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "32"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(str(path))
    px = np.empty(size * size * 4, np.float32)
    image.pixels.foreach_get(px)
    bpy.data.images.remove(image)
    return px.reshape(size, size, 4)


def _straight(px):
    """A render's colour is multiplied by its cover."""
    return np.dstack([px[..., :3] / np.maximum(px[..., 3:], 1e-4), px[..., 3]])


def _look(mat, look: dict, role: str, reach: float, depth: float):
    """Show one role of the near look unlit, cut out by its alpha. Answers what puts it back."""
    mat.use_nodes = True
    tree = mat.node_tree
    output = next((n for n in tree.nodes if n.type == "OUTPUT_MATERIAL"), None) or tree.nodes.new("ShaderNodeOutputMaterial")
    before = output.inputs["Surface"].links[0].from_socket if output.inputs["Surface"].links else None
    made = []

    def node(kind, **inputs):
        n = tree.nodes.new(kind)
        made.append(n)
        for key, value in inputs.items():
            socket = n.inputs[int(key[1:])] if key[1:].isdigit() else n.inputs[key]
            if hasattr(value, "links"):
                tree.links.new(value, socket)
            else:
                socket.default_value = value
        return n

    def picture(path, linear):
        n = node("ShaderNodeTexImage")
        n.image = bpy.data.images.load(str(path), check_existing=True)
        n.image.colorspace_settings.name = "Non-Color" if linear else "sRGB"
        return n.outputs["Color"]

    if role == "albedo":
        near = node("ShaderNodeAmbientOcclusion", Distance=reach * 0.35)
        near.samples = 8
        shade = node("ShaderNodeMath", _0=near.outputs["AO"], _1=depth)
        shade.operation = "MULTIPLY"
        lift = node("ShaderNodeMath", _0=shade.outputs[0], _1=1 - depth)
        lift.operation = "ADD"
        lit = node("ShaderNodeVectorMath", _0=picture(look["albedo"], False))
        lit.operation = "SCALE"
        tree.links.new(lift.outputs[0], lit.inputs["Scale"])
        shown = lit.outputs[0]
    elif role == "normal":
        bent = node("ShaderNodeNormalMap", Color=picture(look["normal"], True))
        # Cycles turns the normal to the viewer on a back face; a leaf keeps its crown's
        side = node("ShaderNodeMath", _0=node("ShaderNodeNewGeometry").outputs["Backfacing"], _1=-1.0, _2=0.5)
        side.operation = "MULTIPLY_ADD"
        half = node("ShaderNodeVectorMath", _0=bent.outputs[0], _1=side.outputs[0], _2=(0.5, 0.5, 0.5))
        half.operation = "MULTIPLY_ADD"
        shown = half.outputs[0]
    else:
        apart = node("ShaderNodeSeparateXYZ", Vector=node("ShaderNodeNewGeometry").outputs["Position"])
        half = node("ShaderNodeMath", _0=apart.outputs["Z"], _1=0.5 / reach, _2=0.5)
        half.operation = "MULTIPLY_ADD"
        shown = half.outputs[0]
    surface = node("ShaderNodeEmission", Color=shown).outputs[0]
    if look.get("alpha"):
        cut = node("ShaderNodeMath", _0=picture(look["alpha"], True), _1=0.5)
        cut.operation = "GREATER_THAN"
        surface = node("ShaderNodeMixShader", _0=cut.outputs[0], _1=node("ShaderNodeBsdfTransparent").outputs[0], _2=surface).outputs[0]
    tree.links.new(surface, output.inputs["Surface"])

    def undo():
        for n in made:
            tree.nodes.remove(n)
        if before is not None:
            tree.links.new(before, output.inputs["Surface"])

    return undo
