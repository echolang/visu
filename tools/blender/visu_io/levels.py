"""Measure how far off the levels of a model look: the millimetres a `.vmod` says as `error` (levelerror.py).

    blender -b --factory-startup --python-exit-code 1 -P tools/blender/visu_io/levels.py -- <out.json> [1/3] <glb> ..
    python3 tools/blender/visu_io/levels.py <out.json> ..

The first draws every level of every part as the game would see it and writes what it found, `1/3` a third of the
files. The second reads such files and lists the levels whose written error is far from the measured one. Neither
changes a model. `ask` does the first for one file, for a publisher whose spec leaves the errors out.

Two levels are drawn from two sides and folded to the points the model covers on the screen at each distance of
`LADDER`. `share` is how much of the model's own picture changed, in per cent. The coarser level will do from where
that is no more than `allowed`. An impostor will do at the soonest once a texel of it covers no more than a pixel.

Plants are measured but not judged: a leaf that lies elsewhere counts as a change, and nobody sees it once the switch
dissolves."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from math import atan, radians
from pathlib import Path

try:
    import numpy as np
except ImportError:  # pragma: no cover - the report needs none
    np = None

if __package__:
    from .levelerror import FOCAL, error_at, metres_at
else:
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    from visu_io.levelerror import FOCAL, error_at, metres_at

# metres at which a switch is tried, a fifth farther each time
LADDER = tuple(round(1.2**i, 2) for i in range(33))
# points along each side of a picture
SIDE = 480
# written and measured are far apart from here on
FAR = 1.6


def dots(size: float, metres: float, focal: float = FOCAL) -> float:
    """Pixels the picture of something `size` metres large covers from `metres` away."""
    return size * 1.12 / max(metres, size * 0.7) * focal


def share(before: list, after: list, empty: list, covers: float, leafy: bool = False) -> float:
    """What of the model's picture changes from one level to the next where it covers `covers` pixels, in per cent."""
    side = before[0].shape[0]
    # leaves are told by how thick they stand, not one by one
    k = max(side // 24 if leafy else 1, min(side // 6, round(side / covers)))
    n = side // k

    def fold(picture):
        return picture[: n * k, : n * k].reshape(n, k, n, k, 3).mean((1, 3))

    most = 0.0
    for a, b, e in zip(before, after, empty):
        a, b, e = fold(a), fold(b), fold(e)
        mask = (np.abs(a - e).max(2) > 0.03) | (np.abs(b - e).max(2) > 0.03)
        off = np.clip(np.abs(a - b).max(2) - 0.03, 0, 0.3)[mask].sum()
        most = max(most, float(off / 0.3 / max(1, mask.sum()) * 100))
    return most


def allowed(covers: float, leafy: bool = False) -> float:
    """The share that may change. More of what is small: nobody sees a tenth of thirty points."""
    return (3.5 + 8 * min(1, max(0, (220 - covers) / 190))) * (1.8 if leafy else 1)


def texel_error(width: float, cell: int) -> float:
    """The error of an impostor `width` metres wide whose pictures are `cell` texels."""
    return round(width / cell * 1000, 4)


def ask(glb: Path) -> dict[str, list[float]]:
    """The errors of every part of an exported model, its `.vmod` and `.vmat` beside it. Another Blender draws them,
    so the open scene is left alone."""
    import bpy

    with tempfile.TemporaryDirectory() as folder:
        out = Path(folder) / "levels.json"
        subprocess.run([bpy.app.binary_path, "-b", "--factory-startup", "--python-exit-code", "1", "-P", __file__, "--", str(out), str(glb)],
                       check=True, stdout=subprocess.DEVNULL)
        told = json.loads(out.read_text())
    return {row["part"]: row["measured"] for row in told}


def fill(parts: list[dict], wanted: set[str], glb: Path) -> bool:
    """Measure the parts in `wanted`, whose spec says no errors, once the model lies on disk with its sheets. Answers
    whether there was something to write again. A level that is never fit to be seen is refused."""
    if not wanted:
        return False
    told = ask(glb)
    for part in parts:
        if part["name"] not in wanted:
            continue
        found = told.get(part["name"], [])
        if None in found:
            raise ValueError(f"part {part['name']}: level {found.index(None) + 1} never looks like the one before it; make it finer or leave it out")
        part["error"] = found
        print(f"levels: {part['name']}: {found} mm, from {[metres_at(e) for e in found]} m", flush=True)
    return True


def report(files: list[str]) -> list[str]:
    """What stands out: levels that come in much nearer or farther than their picture asks for."""
    rows = [row for f in files for row in json.loads(Path(f).read_text())]
    solid = [row for row in rows if not row["plant"]]
    out, levels = [], 0
    for row in sorted(solid, key=lambda r: (r["model"], r["part"])):
        for i, (said, is_) in enumerate(zip(row["written"], row["measured"]), 1):
            levels += 1
            if is_ is None:
                out.append(f"{row['part']:44} level {i}: from {metres_at(said):6.1f} m, never looks like the one before it")
            elif not 1 / FAR < said / is_ < FAR:
                word = "too soon" if said < is_ else "late"
                out.append(f"{row['part']:44} level {i}: from {metres_at(said):6.1f} m, measured {metres_at(is_):6.1f} m, {word}")
    out.append(f"{len(solid)} parts, {levels} levels, {len(out)} stand out; {len(rows) - len(solid)} plants are left to the eye")
    return out


class Stage:
    """An empty room with three lamps that photographs one mesh at a time."""

    def __init__(self, low, high):
        import bpy
        from mathutils import Vector

        self.bpy, self.Vector = bpy, Vector
        self.mid, self.size = (low + high) / 2, max((high - low).length, 1e-4)
        self.shot = tempfile.NamedTemporaryFile(suffix=".png")
        scene = self.scene = bpy.context.scene
        for at, power, wide in (((-1.6, -2.4, 2.2), 420, 1), ((2.4, -1.4, 1.2), 90, 2), ((0.6, 2.6, 2), 160, 1)):
            light = bpy.data.objects.new("light", bpy.data.lights.new("light", "AREA"))
            light.data.energy, light.data.size = power * self.size**2 * 0.16, wide * self.size * 0.5
            light.location = self.mid + Vector(at) * self.size * 0.9
            light.rotation_euler = (self.mid - light.location).to_track_quat("-Z", "Y").to_euler()
            scene.collection.objects.link(light)
        scene.world = bpy.data.worlds.new("room")
        scene.world.use_nodes = True
        sky = scene.world.node_tree.nodes["Background"]
        sky.inputs[0].default_value, sky.inputs[1].default_value = (0.6, 0.64, 0.7, 1), 0.5
        self.eye = bpy.data.objects.new("eye", bpy.data.cameras.new("eye"))
        scene.collection.objects.link(self.eye)
        scene.camera = self.eye
        engines = [e.identifier for e in type(scene.render).bl_rna.properties["engine"].enum_items]
        scene.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in engines else "BLENDER_EEVEE_NEXT"
        scene.eevee.taa_render_samples = 16
        scene.view_settings.view_transform = "Standard"
        scene.render.image_settings.file_format = "PNG"
        scene.render.resolution_x = scene.render.resolution_y = SIDE
        scene.render.filepath = self.shot.name
        self.metres = self.size * 2
        self.eye.data.angle = 2 * atan(self.size * 0.56 / self.metres)
        self.eye.data.clip_start, self.eye.data.clip_end = self.size * 0.01, self.size * 100
        self.obj = bpy.data.objects.new("shown", bpy.data.meshes.new("nothing"))
        scene.collection.objects.link(self.obj)

    def draw(self, mesh) -> list:
        """`mesh` from both sides, None for the empty room."""
        self.obj.hide_render = mesh is None
        if mesh is not None:
            self.obj.data = mesh
        out = []
        for turn in (28, 205):
            self.obj.rotation_euler.z = radians(turn)
            at = self.mid.copy()
            at.rotate(self.obj.rotation_euler)
            self.eye.location = at + self.Vector((0, -1, 0.32)).normalized() * self.metres
            self.eye.rotation_euler = (at - self.eye.location).to_track_quat("-Z", "Y").to_euler()
            self.bpy.ops.render.render(write_still=True)
            image = self.bpy.data.images.load(self.shot.name)
            out.append(np.array(image.pixels[:], dtype="f").reshape(SIDE, SIDE, -1)[::-1, :, :3])
            self.bpy.data.images.remove(image)
        return out


def _material(mat, sheet: Path) -> dict:
    """Give a material what its `.vmat` says; answers that."""
    import bpy

    said = json.loads(sheet.read_text()) if sheet.is_file() else {}
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    shader, end = nodes.new("ShaderNodeBsdfPrincipled"), nodes.new("ShaderNodeOutputMaterial")
    links.new(shader.outputs[0], end.inputs[0])
    shader.inputs["Base Color"].default_value = [*(said.get("fallback") or [1, 1, 1])[:3], 1]
    shader.inputs["Metallic"].default_value = said.get("metallicFactor", 0)
    shader.inputs["Roughness"].default_value = said.get("roughnessFactor", 0.8)
    shader.inputs["Alpha"].default_value = said.get("opacity", 1)
    for field, socket in (("albedo", "Base Color"), ("alpha", "Alpha"), ("rough", "Roughness"), ("metal", "Metallic"), ("normal", "Normal")):
        picture = sheet.parent / f"{said.get(field)}.png"
        if not said.get(field) or not picture.is_file():
            continue
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(picture.resolve()), check_existing=True)
        plug = tex.outputs["Color"]
        if field != "albedo":
            tex.image.colorspace_settings.name = "Non-Color"
        if field == "normal":
            bump = nodes.new("ShaderNodeNormalMap")
            links.new(plug, bump.inputs["Color"])
            plug = bump.outputs["Normal"]
        if field == "alpha":
            cut = nodes.new("ShaderNodeMath")
            cut.operation, cut.inputs[1].default_value = "GREATER_THAN", said.get("alphaCutoff", 0.5)
            links.new(plug, cut.inputs[0])
            plug = cut.outputs[0]
        links.new(plug, shader.inputs[socket])
    return said


def _sheet_of(slot: str, slots: dict[str, str], folder: Path) -> Path:
    """Where the `.vmat` of a slot lies: beside the model, or by its id under the folder the ids start from."""
    said = slots.get(slot, slot)
    for root in [folder, *folder.parents]:
        for name in (said, said.rsplit("/", 1)[-1] if root == folder else said):
            if (root / f"{name}.vmat").is_file():
                return root / f"{name}.vmat"
    return folder / f"{slot}.vmat"


def measure(glb: Path) -> list[dict]:
    """A row for each part of the model that has levels."""
    import bmesh
    import bpy
    from mathutils import Vector

    from visu_io import lod, names

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb))
    sheet = json.loads(glb.with_suffix(".vmod").read_text()) if glb.with_suffix(".vmod").is_file() else {}
    families: dict[str, dict[int, object]] = {}
    for obj in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        families.setdefault(lod.lod_base(obj.name), {})[max(0, lod.lod_level(obj.name))] = obj
    slots = dict(sheet.get("slots") or {})
    for part in (sheet.get("parts") or {}).values():
        slots.update(part.get("slots") or {})
    looks = {m.name: _material(m, _sheet_of(names.stem_from_name(m.name), slots, glb.parent)) for m in bpy.data.materials}
    rows = []
    for part, family in sorted(families.items()):
        said = (sheet.get("parts") or {}).get(part, sheet if len(families) == 1 else {})
        written = said.get("error") or []
        if len(family) < 2 or sorted(family) != list(range(len(family))):
            continue
        meshes, cards = [], {}
        for level in range(len(family)):
            mesh = family[level].data.copy()
            mesh.transform(family[level].matrix_world)
            slot_looks = [looks.get(m.name, {}) if m else {} for m in mesh.materials]
            shape = bmesh.new()
            shape.from_mesh(mesh)
            for face in shape.faces:
                look = slot_looks[face.material_index] if slot_looks else {}
                if look.get("impostor"):
                    # a square cut in two: the diagonal is not its width
                    cards[level] = min(e.calc_length() for e in face.edges), look
            gone = [f for f in shape.faces if slot_looks and (slot_looks[f.material_index].get("impostor") or slot_looks[f.material_index].get("shadowOnly"))]
            bmesh.ops.delete(shape, geom=gone, context="FACES")
            shape.to_mesh(mesh)
            shape.free()
            meshes.append(mesh)
        corners = [v.co for v in meshes[0].vertices]
        if not corners:
            continue
        low, high = [Vector([f(c[a] for c in corners) for a in range(3)]) for f in (min, max)]
        for obj in list(bpy.context.scene.objects):
            bpy.context.scene.collection.objects.unlink(obj) if obj.name in bpy.context.scene.collection.objects else None
            obj.hide_render = True
        stage = Stage(low, high)
        first = meshes[0]
        leaf = [bool(looks.get(m.name, {}).get("alpha")) if m else False for m in first.materials]
        leafy = bool(leaf) and sum(leaf[p.material_index] for p in first.polygons) > 0.3 * len(first.polygons)
        empty, before, measured, at = stage.draw(None), stage.draw(first), [], stage.size
        for level in range(1, len(meshes)):
            if level in cards:
                wide, look = cards[level]
                picture = bpy.data.images.load(str((glb.parent / f"{look['albedo']}.png").resolve()), check_existing=True)
                measured.append(texel_error(wide, picture.size[0] // int(look["impostor"])))
                continue
            after = stage.draw(meshes[level])
            fit = next((d for d in LADDER if d >= at and share(before, after, empty, dots(stage.size, d), leafy) <= allowed(dots(stage.size, d), leafy)), None)
            measured.append(None if fit is None else error_at(fit))
            before, at = after, fit or at
        plant = leafy or bool(cards) or any(look.get("leaf") for look in looks.values())
        rows.append({"plant": plant, "model": str(glb), "part": part, "size": round(stage.size, 3), "leafy": leafy, "written": written, "measured": measured,
                     "triangles": [sum(len(p.vertices) - 2 for p in m.polygons) for m in meshes]})
        for obj in [o for o in bpy.context.scene.collection.objects]:
            bpy.context.scene.collection.objects.unlink(obj)
        print("levels:", part, rows[-1]["written"], measured, flush=True)
    return rows


if __name__ == "__main__":
    if "--" not in sys.argv:
        print("\n".join(report(sys.argv[1:])))
    else:
        words = sys.argv[sys.argv.index("--") + 1 :]
        out, files = Path(words[0]), words[1:]
        if files and "/" in files[0] and not files[0].endswith(".glb"):
            one, of = map(int, files[0].split("/"))
            files = files[1:][one - 1 :: of]
        found = []
        for name in files:
            found += measure(Path(name))
        out.write_text(json.dumps(found, indent=1))
