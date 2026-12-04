"""Headless FBX re-import QA & 4-view render check for CorpseEgg assets.

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Gameplay/render_corpse_egg_meshes.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "Assets/Models/CorpseEgg"
CACHE = ROOT / ".cache/corpse_egg"
CACHE.mkdir(parents=True, exist_ok=True)


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in list(bpy.data.meshes):
        if block.users == 0:
            bpy.data.meshes.remove(block)


def inspect_fbx(fbx_name: str, tri_limit: int) -> dict:
    clear_scene()
    bpy.ops.import_scene.fbx(filepath=str(SRC / fbx_name))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert meshes, f"No meshes imported from {fbx_name}"

    total_tris = 0
    min_y_world = math.inf
    max_y_world = -math.inf
    parts = []
    for obj in meshes:
        mesh = obj.data
        assert len(mesh.vertices) > 0, f"Empty mesh {obj.name}"
        tris = sum(max(1, len(p.vertices) - 2) for p in mesh.polygons)
        total_tris += tris
        for v in mesh.vertices:
            wp = obj.matrix_world @ v.co
            assert all(math.isfinite(c) for c in wp), f"Non-finite vertex in {obj.name}"
            # In Blender Z-up after import: wp.z is height (Roblox Y)
            min_y_world = min(min_y_world, wp.z)
            max_y_world = max(max_y_world, wp.z)
        parts.append({"name": obj.name, "triangles": tris})

    assert total_tris <= tri_limit, f"{fbx_name} exceeds budget: {total_tris} > {tri_limit}"
    return {
        "fbx": fbx_name,
        "totalTriangles": total_tris,
        "minHeight": round(min_y_world, 4),
        "maxHeight": round(max_y_world, 4),
        "parts": parts,
    }


def render_4view(blend_name: str, out_prefix: str, target_z: float, ortho_scale: float) -> None:
    bpy.ops.wm.open_mainfile(filepath=str(SRC / blend_name))
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.render.resolution_x = 480
    scene.render.resolution_y = 480
    scene.render.resolution_percentage = 100
    if scene.world is None:
        scene.world = bpy.data.worlds.new("QAWorld")
    scene.world.color = (0.12, 0.13, 0.17)

    bpy.ops.mesh.primitive_plane_add(size=100, location=(0, 0, -0.01))
    floor = bpy.context.object
    mat = bpy.data.materials.new("Backdrop")
    mat.diffuse_color = (0.06, 0.07, 0.10, 1.0)
    floor.data.materials.append(mat)

    for location, energy, size in [((5, -6, 7), 850, 5), ((-5, -2, 5), 550, 4), ((1, 5, 6), 750, 3)]:
        bpy.ops.object.light_add(type="AREA", location=location)
        light = bpy.context.object
        light.data.energy = energy
        light.data.shape = "DISK"
        light.data.size = size
        light.rotation_euler = (Vector((0, 0, target_z)) - light.location).to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.camera_add()
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = ortho_scale
    scene.camera = camera

    views = [
        ("front", (6.5, -7.5, target_z + 2.2)),
        ("side", (8.5, 0.0, target_z + 0.6)),
        ("back", (-6.5, 7.5, target_z + 2.2)),
        ("top", (0.0, -0.05, 11.0)),
    ]
    for vname, loc in views:
        camera.location = loc
        camera.rotation_euler = (Vector((0, 0, target_z)) - camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(CACHE / f"{out_prefix}_{vname}.png")
        bpy.ops.render.render(write_still=True)


def main() -> None:
    qa = [
        inspect_fbx("MonsterEgg.fbx", 3500),
        inspect_fbx("EggDebris_Broken.fbx", 2000),
        inspect_fbx("EggDebris_Hatched.fbx", 2500),
    ]
    (CACHE / "qa_report.json").write_text(json.dumps(qa, indent=2), encoding="utf-8")
    print(json.dumps(qa, indent=2))

    render_4view("MonsterEgg.blend", "egg", target_z=2.5, ortho_scale=7.0)
    render_4view("EggDebris_Broken.blend", "broken", target_z=2.5, ortho_scale=6.5)
    render_4view("EggDebris_Hatched.blend", "hatched", target_z=1.2, ortho_scale=6.5)


if __name__ == "__main__":
    main()
