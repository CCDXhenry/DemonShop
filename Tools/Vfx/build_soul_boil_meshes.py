"""Blender 5.4.0 headless script: build 3 stylized soul-boil 3D VFX meshes + 4-view QA renders.

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Vfx/build_soul_boil_meshes.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Vfx/SoulBoil"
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
        bsdf.inputs["Emission Strength"].default_value = 1.4
    return mat


def build_loft_tube(
    bm: bmesh.types.BMesh,
    uv_layer: bmesh.types.BMLayerItem,
    rings: list[list[tuple[float, float, float]]],
    closed_u: bool = False,
    cap_start: bool = True,
    cap_end: bool = True,
) -> None:
    n_rings = len(rings)
    n_prof = len(rings[0])
    vert_rings: list[list[bmesh.types.BMVert]] = []
    for ring in rings:
        vert_rings.append([bm.verts.new(rbx_to_blender(*pt)) for pt in ring])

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

    if not closed_u:
        if cap_start:
            try:
                face = bm.faces.new(list(reversed(vert_rings[0])))
                face.smooth = True
            except ValueError:
                pass
        if cap_end:
            try:
                face = bm.faces.new(list(vert_rings[-1]))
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


def create_soul_phantom() -> bpy.types.Object:
    """Stylized terrified soul phantom (~2.8 studs tall, ~1.4 studs wide) with twisted wispy tail.

    Head + upper torso are sculpted with a gently flattened front/back plane so a panic
    FaceDecal projects cleanly without warping. Two raised stylized ghost arms flare from
    the shoulders to amplify the comical "yanked out of the body" silhouette.
    """
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    # Main body + head + corkscrew tail lofted along Y (bottom=-1.48, top=+1.32 -> height=2.80)
    # Smoothly sampled profile curve for an unmistakable floating ghost silhouette
    n_y = 26
    n_seg = 28
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(n_y + 1):
        t = i / n_y
        y = -1.48 + 2.80 * t
        if t < 0.45:
            # Corkscrew wispy tail tapering down from waist to tip
            u = t / 0.45
            rx = 0.03 + 0.43 * (u ** 0.72)
            rz = 0.03 + 0.32 * (u ** 0.72)
            swirl_amp = 0.19 * ((1.0 - u) ** 1.15)
            swirl_ang = (1.0 - u) * math.pi * 2.1
            sx = math.sin(swirl_ang) * swirl_amp
            sz = math.cos(swirl_ang) * swirl_amp * 0.55
            ruffle = 0.08 * math.sin(u * math.pi)
        elif t < 0.68:
            # Torso broadening slightly toward shoulders, then pinching neatly at neck
            u = (t - 0.45) / 0.23
            shoulder_bulge = math.sin(u * math.pi) * 0.06
            neck_pinch = math.exp(-((u - 0.96) / 0.16) ** 2) * 0.11
            rx = 0.46 + shoulder_bulge - neck_pinch
            rz = 0.35 + shoulder_bulge * 0.5 - neck_pinch * 0.65
            sx, sz, ruffle = 0.0, 0.0, 0.0
        else:
            # Big expressive rounded ghost head with clean decal zone
            u = (t - 0.68) / 0.32
            dome = math.sin(u * math.pi)
            rx = 0.05 + 0.52 * (dome ** 0.58)
            rz = 0.05 + 0.39 * (dome ** 0.58)
            sx, sz, ruffle = 0.0, 0.0, 0.0

        ring: list[tuple[float, float, float]] = []
        for j in range(n_seg):
            ang = (2.0 * math.pi * j) / n_seg
            wave = 1.0 + ruffle * math.sin(ang * 5.0 + y * 3.2)
            x = sx + math.cos(ang) * rx * wave
            z_raw = math.sin(ang) * rz * wave
            # Gently flatten the front/back face band so FaceDecal sits smoothly
            if 0.72 <= t <= 0.94 and abs(math.sin(ang)) > 0.6:
                z_raw *= 0.88
            z = sz + z_raw
            ring.append((x, y, z))
        rings.append(ring)
    build_loft_tube(bm, uv_layer, rings, closed_u=False, cap_start=True, cap_end=True)

    # Raised terrified ghost arms flaring out symmetrically from the shoulders
    # Build proper orthogonal frames along each arm's curve so cross-sections stay full & round
    for side in (-1.0, 1.0):
        arm_spine = [
            (Vector((side * 0.28, 0.22, 0.00)), 0.17),
            (Vector((side * 0.48, 0.32, -0.04)), 0.15),
            (Vector((side * 0.64, 0.48, -0.09)), 0.13),
            (Vector((side * 0.74, 0.68, -0.13)), 0.11),
            (Vector((side * 0.74, 0.86, -0.15)), 0.08),
            (Vector((side * 0.69, 0.96, -0.15)), 0.03),
        ]
        arm_rings: list[list[tuple[float, float, float]]] = []
        arm_seg = 14
        for idx, (pt, rad) in enumerate(arm_spine):
            if idx == 0:
                tangent = (arm_spine[1][0] - pt).normalized()
            elif idx == len(arm_spine) - 1:
                tangent = (pt - arm_spine[idx - 1][0]).normalized()
            else:
                tangent = (arm_spine[idx + 1][0] - arm_spine[idx - 1][0]).normalized()
            ref_up = Vector((0.0, 0.0, 1.0))
            b1 = tangent.cross(ref_up)
            if b1.length < 1e-4:
                b1 = Vector((1.0, 0.0, 0.0))
            b1.normalize()
            b2 = tangent.cross(b1).normalized()
            ring = []
            for j in range(arm_seg):
                ang = (2.0 * math.pi * j) / arm_seg
                offset = b1 * (math.cos(ang) * rad) + b2 * (math.sin(ang) * rad * 0.88)
                v = pt + offset
                ring.append((v.x, v.y, v.z))
            arm_rings.append(ring)
        build_loft_tube(bm, uv_layer, arm_rings, closed_u=False, cap_start=True, cap_end=True)

    return finalize_mesh(bm, "SoulPhantomMesh", (0.42, 0.94, 1.0, 1.0))


def create_vortex_column() -> bpy.types.Object:
    """Hollow swirling funnel energy column (~10 studs tall) made of 4 helical fluted ribbons."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    height = 10.0
    steps = 48
    ribbon_count = 4
    twist_total = math.radians(390.0)

    for r_idx in range(ribbon_count):
        base_angle = (2.0 * math.pi * r_idx) / ribbon_count
        rings: list[list[tuple[float, float, float]]] = []
        for i in range(steps + 1):
            t = i / steps
            y = t * height
            # Hourglass vortex profile: base 2.2, waist 1.48 at t=0.32, flared mouth 2.95 at t=1.0
            if t < 0.32:
                u = t / 0.32
                radius = 2.2 - 0.72 * math.sin(u * math.pi * 0.5)
            else:
                u = (t - 0.32) / 0.68
                radius = 1.48 + 1.47 * (u ** 1.42)

            # Taper ribbon width cleanly at bottom and top tips
            env = math.sin(math.pi * t) ** 0.52
            half_arc = math.radians(13.0 + 10.0 * env) * max(0.22, env)
            thick = 0.06 + 0.08 * env
            ang_c = base_angle + twist_total * (t ** 0.92)
            a_left = ang_c - half_arc
            a_right = ang_c + half_arc

            r_in = radius - thick * 0.5
            r_out = radius + thick * 1.15
            # Consistent CCW winding around local tangent so outward normals stay clean
            rings.append([
                (math.cos(a_left) * radius, y, math.sin(a_left) * radius),
                (math.cos(ang_c) * r_in, y, math.sin(ang_c) * r_in),
                (math.cos(a_right) * radius, y, math.sin(a_right) * radius),
                (math.cos(ang_c) * r_out, y, math.sin(ang_c) * r_out),
            ])
        build_loft_tube(bm, uv_layer, rings, closed_u=False, cap_start=True, cap_end=True)

    return finalize_mesh(bm, "SoulVortexColumnMesh", (0.73, 0.36, 1.0, 1.0))


def create_rune_shock_ring() -> bpy.types.Object:
    """Expanding rune shockwave ring (~4.8 studs outer diameter, ~0.45 studs tall)."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    steps = 72
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(steps):
        ang = (2.0 * math.pi * i) / steps
        # 12 stylized rune-crown energy teeth along outer edge
        tooth = abs(math.sin(ang * 6.0)) ** 2.6
        micro = 0.05 * math.cos(ang * 12.0)
        r_in = 1.55 + 0.06 * math.sin(ang * 12.0)
        r_out = 2.05 + 0.36 * tooth + micro  # peak ~2.41 -> diameter ~4.82 studs
        r_mid = 0.42 * r_in + 0.58 * r_out

        # Thick rounded inner collar, flaring upward into crisp rune crown tips
        y_base = 0.0
        y_top_in = 0.24
        y_top_mid = 0.32 + 0.13 * tooth  # peak ~0.45 studs
        y_out = 0.09 + 0.22 * tooth
        cx, cz = math.cos(ang), math.sin(ang)
        rings.append([
            (cx * r_in, y_top_in, cz * r_in),
            (cx * r_mid, y_top_mid, cz * r_mid),
            (cx * r_out, y_out, cz * r_out),
            (cx * r_mid, y_base, cz * r_mid),
        ])
    build_loft_tube(bm, uv_layer, rings, closed_u=True, cap_start=False, cap_end=False)
    return finalize_mesh(bm, "SoulRuneShockRingMesh", (0.42, 0.94, 1.0, 1.0))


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


def render_4view(name: str, obj: bpy.types.Object, ortho_scale: float, center_z: float) -> list[str]:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.render.resolution_x = 384
    scene.render.resolution_y = 384
    scene.render.resolution_percentage = 100
    if scene.world is None:
        scene.world = bpy.data.worlds.new("SoulBoilQAWorld")
    scene.world.use_nodes = False
    scene.world.color = (0.05, 0.05, 0.09)

    target = Vector((0.0, 0.0, center_z))
    dist = ortho_scale * 1.4
    for loc, energy in [
        ((dist * 0.7, -dist * 0.8, center_z + dist * 0.6), 900),
        ((-dist * 0.7, dist * 0.5, center_z + dist * 0.4), 550),
        ((0.0, 0.0, center_z - dist * 0.7), 380),
    ]:
        bpy.ops.object.light_add(type="AREA", location=loc)
        light = bpy.context.object
        light.data.energy = energy
        light.data.size = ortho_scale * 0.6
        light.rotation_euler = (target - light.location).to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.camera_add()
    cam = bpy.context.object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = ortho_scale
    cam.data.clip_end = 200.0
    scene.camera = cam

    views = [
        ("front", (0.0, -dist, center_z)),
        ("side", (dist, 0.0, center_z)),
        ("top", (0.0, -0.05, center_z + dist)),
        ("iso", (dist * 0.72, -dist * 0.72, center_z + dist * 0.52)),
    ]
    out_files: list[str] = []
    for vname, loc in views:
        cam.location = loc
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        out_path = PREVIEW_DIR / f"{name}_{vname}.png"
        scene.render.filepath = str(out_path)
        bpy.ops.render.render(write_still=True)
        out_files.append(str(out_path))
    return out_files


def main() -> None:
    builders = [
        ("SoulPhantomMesh", create_soul_phantom, 3.6, -0.08),
        ("SoulVortexColumnMesh", create_vortex_column, 12.2, 5.0),
        ("SoulRuneShockRingMesh", create_rune_shock_ring, 6.2, 0.2),
    ]
    report = []
    for name, fn, scale, center_z in builders:
        clear_scene()
        obj = fn()
        info = export_single_fbx(name, obj)
        render_4view(name, obj, scale, center_z)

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
