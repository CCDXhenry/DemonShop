"""Blender headless: repack WhiteR15-People v3 15 parts with 1:1 front-projection UVs and export FBX.

Run:
    D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Gameplay/repack_people_v3_uv.py
"""

from __future__ import annotations

import json
import math
import re
from pathlib import Path
from typing import Dict, List, Tuple

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
BODY_DATA_PATH = ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Shared/BodySurfaceData.luau"
OUT_DIR = ROOT / "Assets/Models/WhiteBody"
OUT_FBX = OUT_DIR / "WhiteBody_PeopleV3_FrontUV.fbx"
OUT_BLEND = OUT_DIR / "WhiteBody_PeopleV3_FrontUV.blend"
OUT_REPORT = OUT_DIR / "repack_people_v3_uv_report.json"

FRONT_NORMAL_MIN_Z = 0.08
BACK_SAFE_UVS: Tuple[Tuple[float, float], Tuple[float, float], Tuple[float, float]] = (
    (0.010, 0.990),
    (0.025, 0.990),
    (0.010, 0.975),
)


def parse_body_surface_data(path: Path) -> Dict[str, dict]:
    text = path.read_text(encoding="utf-8")
    parts: Dict[str, dict] = {}
    part_pattern = re.compile(r'parts\["([^"]+)"\]\s*=\s*\{(.*?)\n\}', re.S)
    vec3_pattern = re.compile(r"Vector3\.new\(([^,]+),\s*([^,]+),\s*([^)]+)\)")
    vec2_pattern = re.compile(r"Vector2\.new\(([^,]+),\s*([^)]+)\)")
    tri_pattern = re.compile(r"\{(\d+),\s*(\d+),\s*(\d+)\}")

    for match in part_pattern.finditer(text):
        name = match.group(1)
        body = match.group(2)

        size_m = re.search(r"size\s*=\s*Vector3\.new\(([^)]+)\)", body)
        rest_m = re.search(r"restOffset\s*=\s*Vector3\.new\(([^)]+)\)", body)
        assert size_m and rest_m, f"Missing header fields for part {name}"

        size = tuple(float(x) for x in size_m.group(1).split(","))
        rest = tuple(float(x) for x in rest_m.group(1).split(","))

        verts_block = re.search(r"vertices\s*=\s*\{(.*?)\n\t\},", body, re.S).group(1)
        uvs_block = re.search(r"uvs\s*=\s*\{(.*?)\n\t\},", body, re.S).group(1)
        tris_block = re.search(r"triangles\s*=\s*\{(.*?)\n\t\},", body, re.S).group(1)

        vertices = [(float(a), float(b), float(c)) for a, b, c in vec3_pattern.findall(verts_block)]
        uvs = [(float(u), float(v)) for u, v in vec2_pattern.findall(uvs_block)]
        triangles = [(int(a) - 1, int(b) - 1, int(c) - 1) for a, b, c in tri_pattern.findall(tris_block)]

        parts[name] = {
            "name": name,
            "size": size,
            "restOffset": rest,
            "vertices": vertices,
            "uvs": uvs,
            "triangles": triangles,
        }
    return parts


def compute_projection_bounds(parts: Dict[str, dict]) -> Tuple[float, float, float, float]:
    min_x, max_x = math.inf, -math.inf
    min_y, max_y = math.inf, -math.inf
    for part in parts.values():
        sx, sy, sz = part["size"]
        ox, oy, oz = part["restOffset"]
        verts = [(v[0] * sx + ox, v[1] * sy + oy, v[2] * sz + oz) for v in part["vertices"]]
        for i0, i1, i2 in part["triangles"]:
            a, b, c = Vector(verts[i0]), Vector(verts[i1]), Vector(verts[i2])
            cross = (b - a).cross(c - a)
            norm_len = cross.length
            if norm_len <= 1e-9:
                continue
            if cross.z / norm_len < 0.10:
                continue
            for p in (a, b, c):
                min_x = min(min_x, float(p.x))
                max_x = max(max_x, float(p.x))
                min_y = min(min_y, float(p.y))
                max_y = max(max_y, float(p.y))
    cx = (min_x + max_x) * 0.5
    cy = (min_y + max_y) * 0.5
    half = max(max_x - min_x, max_y - min_y) * 1.06 * 0.5
    return cx - half, cx + half, cy - half, cy + half


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    parts = parse_body_surface_data(BODY_DATA_PATH)
    assert len(parts) == 15, f"Expected 15 parts, got {len(parts)}"
    min_x, max_x, min_y, max_y = compute_projection_bounds(parts)
    span_x = max_x - min_x
    span_y = max_y - min_y

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)

    material = bpy.data.materials.new("PeopleV3White")
    material.diffuse_color = (1.0, 1.0, 1.0, 1.0)
    material.use_nodes = True

    report_parts = {}
    total_tris = 0

    for name in sorted(parts.keys()):
        part = parts[name]
        sx, sy, sz = part["size"]
        ox, oy, _ = part["restOffset"]

        # Roblox local vertices (studs). Blender FBX export (axis_forward='-Z', axis_up='Y')
        # maps Blender (bx, by, bz) -> Roblox (-bx, bz, by).
        # Therefore Roblox (vx, vy, vz) must be written as Blender (-vx, vz, vy) so Roblox receives (vx, vy, vz) without 180° Y flip.
        rbx_local = [(v[0] * sx, v[1] * sy, v[2] * sz) for v in part["vertices"]]
        blender_verts = [(-vx, vz, vy) for vx, vy, vz in rbx_local]
        faces = [list(tri) for tri in part["triangles"]]

        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(blender_verts, [], faces)
        mesh.update()

        uv_layer = mesh.uv_layers.new(name="BodyAtlas")
        front_faces = 0
        back_faces = 0

        for poly_idx, poly in enumerate(mesh.polygons):
            poly.use_smooth = True
            i0, i1, i2 = part["triangles"][poly_idx]
            a = Vector(rbx_local[i0])
            b = Vector(rbx_local[i1])
            c = Vector(rbx_local[i2])
            cross = (b - a).cross(c - a)
            norm_len = cross.length
            is_front = norm_len > 1e-8 and (cross.z / norm_len) >= FRONT_NORMAL_MIN_Z

            if is_front:
                front_faces += 1
                for loop_idx in poly.loop_indices:
                    vidx = mesh.loops[loop_idx].vertex_index
                    vx, vy, _ = rbx_local[vidx]
                    rx = vx + ox
                    ry = vy + oy
                    u = (rx - min_x) / span_x
                    v = (ry - min_y) / span_y
                    uv_layer.data[loop_idx].uv = (u, v)
            else:
                back_faces += 1
                for corner_i, loop_idx in enumerate(poly.loop_indices):
                    uv_layer.data[loop_idx].uv = BACK_SAFE_UVS[corner_i % 3]

        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.location = (ox, -part["restOffset"][2], oy + 3.01)
        obj.data.materials.append(material)

        total_tris += len(faces)
        report_parts[name] = {
            "verts": len(rbx_local),
            "tris": len(faces),
            "frontFaces": front_faces,
            "backFaces": back_faces,
            "size": [round(sx, 6), round(sy, 6), round(sz, 6)],
        }

    bpy.ops.export_scene.fbx(
        filepath=str(OUT_FBX),
        use_selection=False,
        object_types={"MESH"},
        global_scale=0.01,
        axis_forward="-Z",
        axis_up="Y",
        apply_unit_scale=True,
        bake_space_transform=True,
        add_leaf_bones=False,
    )
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT_BLEND))

    # Independent FBX readback check
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.ops.import_scene.fbx(filepath=str(OUT_FBX))
    imported = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert sorted(o.name for o in imported) == sorted(parts.keys()), "Imported FBX part names mismatch"
    assert sum(len(o.data.polygons) for o in imported) == total_tris, "Imported FBX triangle count mismatch"

    OUT_REPORT.write_text(
        json.dumps(
            {
                "bounds": {"minX": min_x, "maxX": max_x, "minY": min_y, "maxY": max_y},
                "totalTris": total_tris,
                "parts": report_parts,
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"Exported {OUT_FBX} ({len(imported)} meshes, {total_tris} tris)")


if __name__ == "__main__":
    main()
