"""Blender 5.4.0 headless script: build 4 stylized monster attack 3D VFX meshes + 4-view QA renders.

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Vfx/build_monster_attack_meshes.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Vfx/MonsterAttack"
MESH_DIR = OUT_DIR / "meshes"
PREVIEW_DIR = OUT_DIR / "preview"
MESH_DIR.mkdir(parents=True, exist_ok=True)
PREVIEW_DIR.mkdir(parents=True, exist_ok=True)


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in list(bpy.data.meshes):
        if block.users == 0:
            bpy.data.meshes.remove(block)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)


def rbx_to_blender(x: float, y: float, z: float) -> tuple[float, float, float]:
    """Convert Roblox Y-up (-Z forward) coordinates to Blender Z-up before FBX export."""
    return (x, -z, y)


def make_preview_material(name: str, rgba: tuple[float, float, float, float]) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = rgba
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is None:
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        out = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
        mat.node_tree.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = 0.25
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = rgba
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 1.6
    return mat


def build_ribbon_tube(
    bm: bmesh.types.BMesh,
    uv_layer: bmesh.types.BMLayerItem,
    rings: list[list[tuple[float, float, float]]],
    closed_u: bool = False,
    cap_ends: bool = True,
) -> None:
    """Connect cross-section rings (each 4 verts: inner, top, outer, bottom) into a manifold mesh."""
    n_rings = len(rings)
    n_prof = len(rings[0])
    vert_rings: list[list[bmesh.types.BMVert]] = []
    for ring in rings:
        v_ring = [bm.verts.new(rbx_to_blender(*pt)) for pt in ring]
        vert_rings.append(v_ring)

    bm.verts.ensure_lookup_table()
    pair_count = n_rings if closed_u else (n_rings - 1)
    for i in range(pair_count):
        i_next = (i + 1) % n_rings
        u0 = i / max(1, pair_count)
        u1 = (i + 1) / max(1, pair_count)
        r0 = vert_rings[i]
        r1 = vert_rings[i_next]
        for j in range(n_prof):
            j_next = (j + 1) % n_prof
            v0 = j / n_prof
            v1 = (j + 1) / n_prof
            try:
                face = bm.faces.new((r0[j], r1[j], r1[j_next], r0[j_next]))
                face.smooth = True
                for loop, uv in zip(face.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                    loop[uv_layer].uv = uv
            except ValueError:
                pass

    if not closed_u and cap_ends:
        for idx, reverse in ((0, True), (n_rings - 1, False)):
            verts = list(reversed(vert_rings[idx])) if reverse else list(vert_rings[idx])
            try:
                face = bm.faces.new(verts)
                face.smooth = True
            except ValueError:
                pass


def finalize_mesh(bm: bmesh.types.BMesh, name: str, color: tuple[float, float, float, float]) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(make_preview_material(f"{name}_Mat", color))
    return obj


def create_slash_crescent() -> bpy.types.Object:
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    steps = 36
    arc_half = math.radians(86.0)
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(steps + 1):
        t = i / steps
        ang = -arc_half + (2.0 * arc_half) * t
        # Taper to razor tips at t=0 and t=1
        env = math.sin(math.pi * t) ** 0.72
        tip_w = max(0.015, env)
        r_outer = 2.0 + 1.55 * env
        r_inner = 2.0 - 0.12 * (1.0 - env) + 0.06 * env
        r_mid = 0.5 * (r_outer + r_inner)
        ridge_y = 0.11 * tip_w
        # Slight diagonal camber for dynamic 3D silhouette
        camber_y = 0.22 * math.sin(ang)

        sx, sz = math.sin(ang), -math.cos(ang)
        rings.append([
            (sx * r_inner, camber_y, sz * r_inner),
            (sx * (r_mid + 0.18 * env), camber_y + ridge_y, sz * (r_mid + 0.18 * env)),
            (sx * r_outer, camber_y, sz * r_outer),
            (sx * (r_mid + 0.18 * env), camber_y - ridge_y, sz * (r_mid + 0.18 * env)),
        ])
    build_ribbon_tube(bm, uv_layer, rings, closed_u=False, cap_ends=True)
    return finalize_mesh(bm, "VfxSlashCrescent", (0.36, 0.88, 1.0, 1.0))


def create_claw_tear() -> bpy.types.Object:
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    # 3 curved parallel claw ribbons
    claw_specs = [
        (0.0, 0.0, 3.55, 0.72, 0.085, 72.0),
        (-0.56, 0.24, 3.15, 0.54, 0.07, 64.0),
        (0.56, -0.24, 3.15, 0.54, 0.07, 64.0),
    ]
    steps = 24
    for y_off, z_roll, radius, width_max, thick_max, half_deg in claw_specs:
        arc_half = math.radians(half_deg)
        rings: list[list[tuple[float, float, float]]] = []
        for i in range(steps + 1):
            t = i / steps
            ang = -arc_half + (2.0 * arc_half) * t
            env = math.sin(math.pi * t) ** 0.80
            w = max(0.012, width_max * env)
            thick = max(0.008, thick_max * env)
            r_in = radius - w * 0.45
            r_out = radius + w * 0.55
            r_mid = 0.5 * (r_in + r_out)
            sx, sz = math.sin(ang), -math.cos(ang)
            cy = y_off + z_roll * math.sin(ang)
            rings.append([
                (sx * r_in, cy, sz * r_in),
                (sx * r_mid, cy + thick, sz * r_mid),
                (sx * r_out, cy, sz * r_out),
                (sx * r_mid, cy - thick, sz * r_mid),
            ])
        build_ribbon_tube(bm, uv_layer, rings, closed_u=False, cap_ends=True)
    return finalize_mesh(bm, "VfxClawTear", (1.0, 0.24, 0.28, 1.0))


def create_shock_ring() -> bpy.types.Object:
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    steps = 44
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(steps):
        ang = (2.0 * math.pi * i) / steps
        wave = 1.0 + 0.08 * math.sin(ang * 6.0)
        r_in = 1.55 * wave
        r_out = 2.65 * wave
        r_mid = 0.45 * r_in + 0.55 * r_out
        cx, cz = math.cos(ang), math.sin(ang)
        rings.append([
            (cx * r_in, 0.28, cz * r_in),
            (cx * r_mid, 0.36, cz * r_mid),
            (cx * r_out, 0.0, cz * r_out),
            (cx * r_mid, 0.06, cz * r_mid),
        ])
    build_ribbon_tube(bm, uv_layer, rings, closed_u=True, cap_ends=False)
    return finalize_mesh(bm, "VfxShockRing", (1.0, 0.52, 0.22, 1.0))


def create_void_rift() -> bpy.types.Object:
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    steps = 56
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(steps):
        ang = (2.0 * math.pi * i) / steps
        # 8 jagged abyssal spikes around the perimeter
        spike = abs(math.sin(ang * 4.0)) ** 3.2
        asym = 0.22 * math.sin(ang * 3.0 + 0.7)
        r_in = 1.28 + 0.14 * math.cos(ang * 5.0)
        r_out = 2.25 + 1.45 * spike + asym
        r_mid = 0.42 * r_in + 0.58 * r_out
        lift = 0.38 * spike + 0.10 * math.sin(ang * 2.0)
        thick = 0.07 + 0.09 * spike
        cx, cz = math.cos(ang), math.sin(ang)
        rings.append([
            (cx * r_in, 0.14, cz * r_in),
            (cx * r_mid, lift + thick, cz * r_mid),
            (cx * r_out, lift * 1.15, cz * r_out),
            (cx * r_mid, lift - thick, cz * r_mid),
        ])
    build_ribbon_tube(bm, uv_layer, rings, closed_u=True, cap_ends=False)
    return finalize_mesh(bm, "VfxVoidRift", (0.72, 0.18, 0.92, 1.0))


def export_single_fbx(name: str, obj: bpy.types.Object) -> dict:
    path = MESH_DIR / f"{name}.fbx"
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.fbx(
        filepath=str(path),
        use_selection=True,
        object_types={"MESH"},
        axis_forward="-Z",
        axis_up="Y",
        apply_unit_scale=True,
        bake_space_transform=True,
        add_leaf_bones=False,
    )
    tris = sum(max(1, len(p.vertices) - 2) for p in obj.data.polygons)
    verts = len(obj.data.vertices)
    dims = [round(float(d), 3) for d in obj.dimensions]
    return {"name": name, "fbx": str(path.relative_to(ROOT)), "triangles": tris, "vertices": verts, "dimensions": dims}


def render_4view(name: str, obj: bpy.types.Object) -> list[str]:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.render.resolution_x = 384
    scene.render.resolution_y = 384
    scene.render.resolution_percentage = 100
    if scene.world is None:
        scene.world = bpy.data.worlds.new("VfxQAWorld")
    scene.world.use_nodes = False
    scene.world.color = (0.06, 0.06, 0.09)

    for loc, energy in [((6, -6, 7), 800), ((-6, 4, 6), 500), ((0, 0, -6), 350)]:
        bpy.ops.object.light_add(type="AREA", location=loc)
        light = bpy.context.object
        light.data.energy = energy
        light.data.size = 4.0
        light.rotation_euler = (Vector((0, 0, 0)) - light.location).to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.camera_add()
    cam = bpy.context.object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 8.2
    scene.camera = cam

    views = [
        ("front", (0.0, -9.0, 1.8)),
        ("side", (9.0, 0.0, 1.8)),
        ("top", (0.0, -0.05, 9.5)),
        ("iso", (6.5, -6.5, 5.5)),
    ]
    out_files: list[str] = []
    for vname, loc in views:
        cam.location = loc
        cam.rotation_euler = (Vector((0, 0, 0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        out_path = PREVIEW_DIR / f"{name}_{vname}.png"
        scene.render.filepath = str(out_path)
        bpy.ops.render.render(write_still=True)
        out_files.append(str(out_path))
    return out_files


def main() -> None:
    builders = [
        ("VfxSlashCrescent", create_slash_crescent),
        ("VfxClawTear", create_claw_tear),
        ("VfxShockRing", create_shock_ring),
        ("VfxVoidRift", create_void_rift),
    ]
    report = []
    for name, fn in builders:
        clear_scene()
        obj = fn()
        info = export_single_fbx(name, obj)
        render_4view(name, obj)

        # Re-import verification
        clear_scene()
        bpy.ops.import_scene.fbx(filepath=str(MESH_DIR / f"{name}.fbx"))
        imported = [o for o in bpy.context.scene.objects if o.type == "MESH"]
        assert len(imported) == 1, f"Expected 1 mesh in {name}.fbx, got {len(imported)}"
        m = imported[0].data
        assert len(m.uv_layers) > 0, f"Missing UV layer in {name}.fbx"
        for v in m.vertices:
            assert all(math.isfinite(c) for c in v.co), f"Non-finite vertex in {name}.fbx"
        info["reimportTriangles"] = sum(max(1, len(p.vertices) - 2) for p in m.polygons)
        report.append(info)

    (OUT_DIR / "mesh_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
