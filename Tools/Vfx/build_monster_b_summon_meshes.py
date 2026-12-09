"""Blender 5.4.0 headless script: build 5 stylized abyssal summon 3D VFX meshes + 4-view QA renders.

Meshes:
  1. AbyssRiftCore: jagged irregular abyssal pit/void core (span ~8 studs, base aligned at Y=0)
  2. AbyssRiftRim: cracked molten/dark-crimson lip hugging the rift perimeter
  3. AbyssTentacle: curved tapered Eldritch tentacle with ridge/sucker silhouette (pivot at (0,0,0), height ~4.5 studs)
  4. AbyssChainArc: heavy 8-link jagged abyssal chain arc spanning from rim toward center (origin at arc base)
  5. AbyssShockwaveRing: distorted ground shockwave ring with jagged dark-mist skirt (radius ~4.0 studs, base at Y=0)

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Vfx/build_monster_b_summon_meshes.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Vfx/MonsterBSummon"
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


def make_preview_material(name: str, rgba: tuple[float, float, float, float], emission: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = rgba
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is None:
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        out = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
        mat.node_tree.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = 0.35
    if emission > 0.0:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = rgba
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def finalize_mesh(
    bm: bmesh.types.BMesh,
    name: str,
    color: tuple[float, float, float, float],
    emission: float = 0.0,
    smooth: bool = True,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(make_preview_material(f"{name}_Mat", color, emission=emission))
    return obj


def build_closed_tube(
    bm: bmesh.types.BMesh,
    uv_layer: bmesh.types.BMLayerItem,
    rings: list[list[tuple[float, float, float]]],
    closed_u: bool = False,
    cap_ends: bool = True,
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
    if not closed_u and cap_ends:
        for idx, reverse in ((0, True), (n_rings - 1, False)):
            verts = list(reversed(vert_rings[idx])) if reverse else list(vert_rings[idx])
            try:
                face = bm.faces.new(verts)
                face.smooth = True
            except ValueError:
                pass


def rift_outer_radius(ang: float) -> float:
    """Organic jagged abyssal crack radius (~3.4 to 4.15 studs, total span ~8 studs)."""
    major = 0.45 * math.sin(ang * 3.0 + 0.4) + 0.32 * math.cos(ang * 5.0 - 0.8)
    jagged = 0.24 * math.sin(ang * 11.0 + 1.2) + 0.14 * math.cos(ang * 17.0)
    return 3.45 + major + jagged


def create_abyss_rift_core() -> bpy.types.Object:
    """Flat-bottomed cratered void disk with deep central basin and jagged outer teeth (Y>=0)."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    sectors = 48
    radial_steps = 5

    # Bottom flat disk + inner recessed void cavity
    center_top = bm.verts.new(rbx_to_blender(0.0, 0.02, 0.0))
    center_bot = bm.verts.new(rbx_to_blender(0.0, 0.0, 0.0))

    top_rings: list[list[bmesh.types.BMVert]] = []
    for r_idx in range(1, radial_steps + 1):
        frac = r_idx / radial_steps
        ring: list[bmesh.types.BMVert] = []
        for s_idx in range(sectors):
            ang = (2.0 * math.pi * s_idx) / sectors
            r_max = rift_outer_radius(ang)
            rad = r_max * frac
            # Slight sunken basin inside, rising gently at jagged rim
            if frac < 0.72:
                y = 0.02 + 0.03 * (frac / 0.72)
            else:
                rim_t = (frac - 0.72) / 0.28
                spike = max(0.0, math.sin(ang * 7.0 + 0.5)) * 0.08
                y = 0.05 + 0.14 * rim_t + spike * rim_t
            ring.append(bm.verts.new(rbx_to_blender(math.cos(ang) * rad, y, math.sin(ang) * rad)))
        top_rings.append(ring)

    bot_ring: list[bmesh.types.BMVert] = []
    for s_idx in range(sectors):
        ang = (2.0 * math.pi * s_idx) / sectors
        r_max = rift_outer_radius(ang) * 0.98
        bot_ring.append(bm.verts.new(rbx_to_blender(math.cos(ang) * r_max, 0.0, math.sin(ang) * r_max)))

    bm.verts.ensure_lookup_table()

    # Center fan top
    for s_idx in range(sectors):
        s_next = (s_idx + 1) % sectors
        f = bm.faces.new((center_top, top_rings[0][s_next], top_rings[0][s_idx]))
        f.smooth = True
        for loop in f.loops:
            v = loop.vert.co
            loop[uv_layer].uv = (0.5 + v.x / 8.5, 0.5 + v.y / 8.5)

    # Radial bands top
    for r_idx in range(radial_steps - 1):
        r0 = top_rings[r_idx]
        r1 = top_rings[r_idx + 1]
        for s_idx in range(sectors):
            s_next = (s_idx + 1) % sectors
            f = bm.faces.new((r0[s_idx], r0[s_next], r1[s_next], r1[s_idx]))
            f.smooth = True
            for loop in f.loops:
                v = loop.vert.co
                loop[uv_layer].uv = (0.5 + v.x / 8.5, 0.5 + v.y / 8.5)

    # Outer lip wall down to Y=0
    outer_top = top_rings[-1]
    for s_idx in range(sectors):
        s_next = (s_idx + 1) % sectors
        f = bm.faces.new((outer_top[s_idx], outer_top[s_next], bot_ring[s_next], bot_ring[s_idx]))
        f.smooth = False
        for loop in f.loops:
            loop[uv_layer].uv = (s_idx / sectors, 0.0)

    # Bottom cap
    for s_idx in range(sectors):
        s_next = (s_idx + 1) % sectors
        f = bm.faces.new((center_bot, bot_ring[s_idx], bot_ring[s_next]))
        f.smooth = False
        for loop in f.loops:
            loop[uv_layer].uv = (0.5, 0.5)

    return finalize_mesh(bm, "AbyssRiftCore", (0.04, 0.02, 0.06, 1.0), emission=0.0, smooth=False)


def create_abyss_rift_rim() -> bpy.types.Object:
    """Cracked glowing rim + inward jagged tooth fissures hugging AbyssRiftCore."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    sectors = 64
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(sectors):
        ang = (2.0 * math.pi * i) / sectors
        base_r = rift_outer_radius(ang)
        crack_spike = abs(math.sin(ang * 8.0 + 0.3)) ** 2.4
        r_in = base_r - 0.28 - 0.35 * crack_spike
        r_out = base_r + 0.38 + 0.55 * crack_spike
        r_mid = 0.45 * r_in + 0.55 * r_out
        y_base = 0.04
        y_crest = 0.22 + 0.14 * crack_spike
        cx, cz = math.cos(ang), math.sin(ang)
        rings.append([
            (cx * r_in, y_base + 0.04, cz * r_in),
            (cx * r_mid, y_crest, cz * r_mid),
            (cx * r_out, y_base, cz * r_out),
            (cx * r_mid, y_base, cz * r_mid),
        ])
    build_closed_tube(bm, uv_layer, rings, closed_u=True, cap_ends=False)
    return finalize_mesh(bm, "AbyssRiftRim", (0.82, 0.07, 0.12, 1.0), emission=2.2, smooth=False)


def create_abyss_tentacle() -> bpy.types.Object:
    """Tapered Eldritch tentacle curving up from root (0,0,0) to height ~4.6 studs with jagged dorsal ridges."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    steps = 28
    prof_sides = 10

    def spine_pos(t: float) -> Vector:
        # Root at (0,0,0), sweeps slightly outward (-Z) then whips upward & inward
        y = 4.65 * (t ** 0.92)
        z = -0.85 * math.sin(math.pi * t * 1.15) - 0.35 * (t ** 2)
        x = 0.42 * math.sin(math.pi * t * 1.8)
        return Vector((x, y, z))

    rings: list[list[tuple[float, float, float]]] = []
    for i in range(steps + 1):
        t = i / steps
        p = spine_pos(t)
        p_next = spine_pos(min(1.0, t + 0.02)) if t < 0.99 else spine_pos(1.0)
        p_prev = spine_pos(max(0.0, t - 0.02)) if t > 0.01 else spine_pos(0.0)
        tangent = (p_next - p_prev).normalized()
        up_ref = Vector((1.0, 0.0, 0.0)) if abs(tangent.x) < 0.85 else Vector((0.0, 0.0, 1.0))
        side_a = tangent.cross(up_ref).normalized()
        side_b = tangent.cross(side_a).normalized()

        # Thick muscular root tapering to razor whip tip
        base_rad = max(0.028, 0.42 * ((1.0 - t) ** 0.78) + 0.03 * math.sin(t * math.pi * 6.0) * (1.0 - t))
        ring_pts: list[tuple[float, float, float]] = []
        for j in range(prof_sides):
            phi = (2.0 * math.pi * j) / prof_sides
            # Dorsal ridge + organic sucker bumps
            ridge = 1.0 + (0.28 if j in (0, 5) else 0.0) + 0.12 * math.sin(t * math.pi * 10.0) * math.cos(phi * 2.0)
            r = base_rad * ridge
            offset = (side_a * math.cos(phi) + side_b * math.sin(phi)) * r
            pos = p + offset
            if i == 0:
                pos.y = max(0.0, pos.y)
            ring_pts.append((pos.x, pos.y, pos.z))
        rings.append(ring_pts)

    build_closed_tube(bm, uv_layer, rings, closed_u=False, cap_ends=True)
    return finalize_mesh(bm, "AbyssTentacle", (0.10, 0.06, 0.12, 1.0), emission=0.0, smooth=True)


def add_chain_link(
    bm: bmesh.types.BMesh,
    uv_layer: bmesh.types.BMLayerItem,
    center: Vector,
    forward: Vector,
    normal: Vector,
    length: float,
    width: float,
    wire_r: float,
) -> None:
    """Create a stylized octagonal-section jagged chain link oriented along forward/normal."""
    fwd = forward.normalized()
    nrm = (normal - fwd * normal.dot(fwd)).normalized()
    binrm = fwd.cross(nrm).normalized()

    loop_steps = 12
    tube_sides = 5
    half_straight = max(0.05, length * 0.5 - width * 0.5)
    half_w = width * 0.5

    rings: list[list[tuple[float, float, float]]] = []
    for i in range(loop_steps):
        u = i / loop_steps
        theta = u * 2.0 * math.pi
        # Stadium curve in (fwd, nrm) plane
        c = math.cos(theta)
        s = math.sin(theta)
        cx = half_w * c + (half_straight if c >= 0 else -half_straight)
        cy = half_w * s
        # Tangent in local 2D plane
        tx = -half_w * s
        ty = half_w * c
        t_vec = (fwd * tx + nrm * ty).normalized()
        n_out = t_vec.cross(binrm).normalized()
        p_center = center + fwd * cx + nrm * cy

        ring: list[tuple[float, float, float]] = []
        for j in range(tube_sides):
            phi = (2.0 * math.pi * j) / tube_sides
            off = (n_out * math.cos(phi) + binrm * math.sin(phi)) * wire_r
            wp = p_center + off
            ring.append((wp.x, wp.y, wp.z))
        rings.append(ring)

    build_closed_tube(bm, uv_layer, rings, closed_u=True, cap_ends=False)


def create_abyss_chain_arc() -> bpy.types.Object:
    """8 interlocking heavy abyssal chain links arching from ground origin (0,0,0) up toward (0, 2.2, -3.6)."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    links = 8
    for i in range(links):
        t = (i + 0.5) / links
        # Arch rising from Y=0.15 at origin up to Y=2.3, pulling radially inward along -Z
        z = -4.2 * t
        y = 0.18 + 2.35 * math.sin(t * math.pi * 0.65)
        x = 0.14 * math.sin(t * math.pi * 2.0)
        t_next = min(1.0, t + 0.05)
        z_n = -4.2 * t_next
        y_n = 0.18 + 2.35 * math.sin(t_next * math.pi * 0.65)
        x_n = 0.14 * math.sin(t_next * math.pi * 2.0)
        fwd = Vector((x_n - x, y_n - y, z_n - z)).normalized()
        ref = Vector((1.0, 0.0, 0.0)) if (i % 2 == 0) else Vector((0.0, 1.0, 0.0))
        if abs(fwd.dot(ref)) > 0.9:
            ref = Vector((0.0, 0.0, 1.0))
        add_chain_link(bm, uv_layer, Vector((x, y, z)), fwd, ref, length=0.84, width=0.44, wire_r=0.095)

    return finalize_mesh(bm, "AbyssChainArc", (0.14, 0.10, 0.16, 1.0), emission=0.0, smooth=False)


def create_abyss_shockwave_ring() -> bpy.types.Object:
    """Distorted abyssal shockwave ring + jagged mist skirt (outer radius ~4.2 studs, base Y=0)."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    steps = 56
    rings: list[list[tuple[float, float, float]]] = []
    for i in range(steps):
        ang = (2.0 * math.pi * i) / steps
        spike = abs(math.sin(ang * 5.0 + 0.6)) ** 2.0
        wave = 1.0 + 0.10 * math.sin(ang * 3.0)
        r_in = 1.95 * wave
        r_out = (3.45 + 0.85 * spike) * wave
        r_mid = 0.35 * r_in + 0.65 * r_out
        skirt_h = 0.42 + 0.68 * spike
        cx, cz = math.cos(ang), math.sin(ang)
        rings.append([
            (cx * r_in, 0.04, cz * r_in),
            (cx * r_mid, skirt_h, cz * r_mid),
            (cx * r_out, 0.0, cz * r_out),
            (cx * r_mid, 0.0, cz * r_mid),
        ])
    build_closed_tube(bm, uv_layer, rings, closed_u=True, cap_ends=False)
    return finalize_mesh(bm, "AbyssShockwaveRing", (0.88, 0.12, 0.18, 1.0), emission=1.8, smooth=True)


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
    return {
        "name": name,
        "fbx": str(path.relative_to(ROOT)),
        "triangles": tris,
        "vertices": verts,
        "dimensions": dims,
    }


def render_4view(name: str, obj: bpy.types.Object) -> list[str]:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.render.resolution_x = 384
    scene.render.resolution_y = 384
    scene.render.resolution_percentage = 100
    if scene.world is None:
        scene.world = bpy.data.worlds.new("AbyssQAWorld")
    scene.world.use_nodes = False
    scene.world.color = (0.14, 0.13, 0.18)

    for loc, energy in [((6, -6, 8), 900), ((-6, 4, 7), 650), ((0, 0, -5), 350)]:
        bpy.ops.object.light_add(type="AREA", location=loc)
        light = bpy.context.object
        light.data.energy = energy
        light.data.size = 4.5
        light.rotation_euler = (Vector((0, 0, 1.0)) - light.location).to_track_quat("-Z", "Y").to_euler()

    # Compute bounding center & ortho scale dynamically per asset
    corners = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    min_c = Vector((min(v.x for v in corners), min(v.y for v in corners), min(v.z for v in corners)))
    max_c = Vector((max(v.x for v in corners), max(v.y for v in corners), max(v.z for v in corners)))
    center = (min_c + max_c) * 0.5
    span = max((max_c - min_c).x, (max_c - min_c).y, (max_c - min_c).z, 2.0)

    bpy.ops.object.camera_add()
    cam = bpy.context.object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = span * 1.35
    scene.camera = cam

    dist = span * 1.8
    views = [
        ("front", center + Vector((0.0, -dist, dist * 0.18))),
        ("side", center + Vector((dist, 0.0, dist * 0.18))),
        ("top", center + Vector((0.0, -0.05, dist))),
        ("iso", center + Vector((dist * 0.72, -dist * 0.72, dist * 0.60))),
    ]
    out_files: list[str] = []
    for vname, loc in views:
        cam.location = loc
        cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()
        out_path = PREVIEW_DIR / f"{name}_{vname}.png"
        scene.render.filepath = str(out_path)
        bpy.ops.render.render(write_still=True)
        out_files.append(str(out_path))
    return out_files


def main() -> None:
    builders = [
        ("AbyssRiftCore", create_abyss_rift_core, 2500),
        ("AbyssRiftRim", create_abyss_rift_rim, 2500),
        ("AbyssTentacle", create_abyss_tentacle, 2500),
        ("AbyssChainArc", create_abyss_chain_arc, 3000),
        ("AbyssShockwaveRing", create_abyss_shockwave_ring, 2500),
    ]
    report = []
    for name, fn, tri_limit in builders:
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
        min_z = math.inf
        for v in m.vertices:
            wp = imported[0].matrix_world @ v.co
            assert all(math.isfinite(c) for c in wp), f"Non-finite vertex in {name}.fbx"
            min_z = min(min_z, wp.z)
        re_tris = sum(max(1, len(p.vertices) - 2) for p in m.polygons)
        assert 80 <= re_tris <= tri_limit, f"{name} tri count out of budget: {re_tris}"
        info["reimportTriangles"] = re_tris
        info["minHeightY"] = round(float(min_z), 4)
        report.append(info)

    (OUT_DIR / "mesh_qa.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
