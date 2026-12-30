"""One call from detailed source meshes to a folder the cooker takes, without the UI.

    from visu_io import publish
    publish.publish(objects, Path("assets/cook/props/bed/bed.glb"), spec)

`spec` is plain data, so a prop keeps it as JSON beside its `.blend`:

    triangles   budget of the full-detail mesh
    lods        triangles of `_L1_`, `_L2_`, ..
    apart       true for what is built of boards or stones: each loose part is thinned by itself
    errors      how far off each of them looks, in millimetres (levelerror.py); left out, they are measured (levels.py)
    size        texels across albedo, normal and roughness (occlusion and metal take half)
    sizes       atlas -> its own size, for one that needs less: {"flame": 64}
    halves      more roles that may take half: ["rough"]
    compress    write block-compressed textures (default true)
    materials   exported material -> its `.vmat` keys; `detail` may be a table:
                {"normal": file, "cavity": file, "metres": tile width, "size": texels}
"""

from __future__ import annotations

import json
import time
from pathlib import Path
from typing import Any

import bpy
import numpy as np

from . import bake, check, export, levels as measuring, lods, names, vmat

_STEMS = {"albedo": "albedo", "normal": "normal", "rough": "roughness", "metal": "metallic", "ao": "ao"}


def texels(spec: dict[str, Any], atlas: str) -> tuple[int, dict[str, int]]:
    """How large an atlas is, and each of its maps."""
    size = int(spec.get("sizes", {}).get(atlas, spec.get("size", 2048)))
    sizes = {"albedo": size, "normal": size, "rough": size, "ao": size // 2, "metal": size // 2}
    sizes.update({role: size // 2 for role in spec.get("halves", [])})
    return size, sizes


def distinct(model: str, materials: list[str]) -> None:
    """A material and a model of one name in one folder are one id to the cooker."""
    if model in materials:
        raise ValueError(f"material {model} has the model's own name: rename it")


def publish(sources: list, glb_path: Path, spec: dict[str, Any], root: Path) -> list[str]:
    """Bake, thin, export and check. Answers what `check` found; paths in `spec` are from `root`."""
    clock = time.time()

    def said(what: str) -> None:
        nonlocal clock
        print(f"publish: {what} ({time.time() - clock:.0f} s)", flush=True)
        clock = time.time()

    scene = bpy.context.scene
    distinct(glb_path.stem, [_exported(s.material) for o in sources for s in o.material_slots])
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    work = bpy.data.collections.new("publish")
    scene.collection.children.link(work)
    highs, atlases = [], {}
    for obj in sources:
        high = bake.realise(obj, obj.name + "_high", work)
        low = bake.realise(obj, obj.name + "_low", work, int(obj["visu_tris"]))
        obj.hide_render = True
        highs.append(high)
        atlases.setdefault(obj["visu_atlas"], []).append((high, low))
    said(f"{len(sources)} parts thinned")

    keys, stems = {}, {}
    floor = _floor()
    for name, pairs in atlases.items():
        size, sizes = texels(spec, name)
        metres = bake.pack([low for _, low in pairs], size)
        used = sorted({_exported(s.material) for high, _ in pairs for s in high.material_slots})
        lows = [low for _, low in pairs]
        for low in lows + highs:
            low.hide_render = True
        for high, _ in pairs:
            high.hide_render = False
        others = [h for h in highs if h not in [p[0] for p in pairs]] + [floor]
        maps = bake.bake_atlas([h for h, _ in pairs], lows, sizes, others=others)
        for role, px in maps.items():
            if role == "metal" and px[..., 0].max() < 0.02:
                continue
            stem = f"{name}_{_STEMS[role]}"
            bake.save(glb_path.parent / f"{stem}.png", bake.fill(px), srgb=role == "albedo", normal=role == "normal")
            _vtex(glb_path.parent / f"{stem}.vtex", role != "albedo", spec)
            for material in used:
                keys.setdefault(material, {})[role] = stem
        for material in used:
            if stems.setdefault(material, name) != name:
                raise ValueError(f"material {material} is in two atlases: {stems[material]}, {name}")
            keys[material]["metres"] = metres
        said(f"{name}: {metres:.2f} m a tile, {size / metres:.0f} texels a metre")

    base = _join([low for pairs in atlases.values() for _, low in pairs], glb_path.stem)
    levels = lods.make(base, spec.get("lods", []), scene.collection, bool(spec.get("apart")))
    export.write_glb(bpy.context, [base] + levels, glb_path)
    _sidecars(glb_path, base, keys, spec, root)
    said("exported")
    found = check.problems(glb_path, int(spec.get("triangles", 0)))
    said("checked")
    return found


def _exported(material) -> str:
    return material.get("visu_material") or names.stem_from_name(material.name)


def _floor():
    mesh = bpy.data.meshes.new("floor")
    mesh.from_pydata([(-9, -9, 0), (9, -9, 0), (9, 9, 0), (-9, 9, 0)], [], [(0, 1, 2, 3)])
    obj = bpy.data.objects.new("floor", mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _join(lows: list, name: str):
    """The light meshes as one object with one slot per exported material and one UV map."""
    slots: dict[str, Any] = {}
    for low in lows:
        for i, slot in enumerate(low.material_slots):
            stem = _exported(slot.material)
            if stem not in slots:
                slots[stem] = bpy.data.materials.new("out_" + stem)
            low.data.materials[i] = slots[stem]
        layers = low.data.uv_layers
        for layer in [x.name for x in layers if x.name != bake.ATLAS_UV]:
            layers.remove(layers[layer])
        low.hide_render = False
    bpy.ops.object.select_all(action="DESELECT")
    for low in lows:
        low.select_set(True)
    bpy.context.view_layer.objects.active = lows[0]
    if len(lows) > 1:
        bpy.ops.object.join()
    base = bpy.context.view_layer.objects.active
    for old in [m for m in bpy.data.materials if m.name in slots]:
        old.name = old.name + "_source"
    for stem, material in slots.items():
        material.name = stem
    base.name = base.data.name = name
    return base


def _vtex(path: Path, linear: bool, spec: dict[str, Any]) -> None:
    data: dict[str, Any] = {}
    if linear:
        data["srgb"] = False
    if spec.get("compress", True):
        data["format"] = "compressed"
    path.write_text(json.dumps(data, indent=4) + "\n")


def tiled(folder: Path, stem: str, value: dict[str, Any], metres: float, spec: dict[str, Any], root: Path) -> dict[str, Any]:
    """Write the tiling `detail` of material `stem`, whose atlas is `metres` wide; answers its `.vmat` keys."""
    tile = f"{stem}_detail"
    cavity = root / value["cavity"] if value.get("cavity") else None
    px = bake.detail(root / value["normal"], cavity, int(value.get("size", 512)), float(value.get("relief", 1)))
    bake.save(folder / f"{tile}.png", px)
    _vtex(folder / f"{tile}.vtex", True, spec)
    return {"detail": tile, "detailScale": round(metres / float(value["metres"]), 3)}


def _sidecars(glb_path: Path, base, keys: dict, spec: dict[str, Any], root: Path) -> None:
    folder = glb_path.parent
    materials = {}
    for stem, maps in keys.items():
        metres = maps.pop("metres")
        data = {"roughnessFactor": 1.0, "metallicFactor": 1.0 if "metal" in maps else 0.0, **maps}
        for key, value in spec.get("materials", {}).get(stem, {}).items():
            if key != "detail" or not isinstance(value, dict):
                data[key] = value
                continue
            data.update(tiled(folder, stem, value, metres, spec, root))
        materials[stem] = data
    part = {
        "name": base.name,
        "slots": {stem: stem for stem in materials},
        "error": spec.get("errors", []),
        "cullDistance": spec.get("cullDistance", 0),
        "sway": spec.get("sway", 0),
    }
    wanted = {base.name} if spec.get("lods") and "errors" not in spec else set()
    export.write_asset(glb_path, export.assembly_for_parts(glb_path.stem, names.folder_id(glb_path), [part]), materials, {})
    if measuring.fill([part], wanted, glb_path):
        export.write_asset(glb_path, export.assembly_for_parts(glb_path.stem, names.folder_id(glb_path), [part]), materials, {})
