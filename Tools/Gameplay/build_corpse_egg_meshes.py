"""Blender headless: generate MonsterEgg, EggDebris_Broken, and EggDebris_Hatched FBX assets.

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Gameplay/build_corpse_egg_meshes.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path
import random

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "Assets/Models/CorpseEgg"
OUT.mkdir(parents=True, exist_ok=True)


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in list(bpy.data.meshes):
        if block.users == 0:
            bpy.data.meshes.remove(block)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)


def make_material(name: str, rgba: tuple[float, float, float, float], roughness: float, emission: float = 0.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = rgba
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is None:
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        out = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
        mat.node_tree.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = roughness
    if emission > 0.0:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = rgba
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def rbx_to_blender(p: tuple[float, float, float]) -> tuple[float, float, float]:
    """Convert Roblox Y-up (-Z forward) coordinates to Blender Z-up before FBX export."""
    x, y, z = p
    return (x, -z, y)


def egg_surface(v: float, theta: float) -> tuple[float, float, float]:
    """Parametric organic egg surface in Roblox Y-up coords. v in [0,1], theta in [0, 2*pi]."""
    v_clamped = max(0.0, min(1.0, v))
    height = 5.05
    y = 0.15 + height * (0.5 - 0.5 * math.cos(math.pi * v_clamped))
    # Pear/ovoid silhouette: fuller bottom, slightly tapered apex.
    sin_v = math.sin(math.pi * v_clamped)
    base_rad = (sin_v ** 0.72) * (2.08 - 0.56 * v_clamped)
    # Organic fleshy ridges and subtle asymmetry.
    rib = 1.0 + 0.048 * math.sin(6.0 * theta + 2.2 * v_clamped) + 0.032 * math.cos(11.0 * theta - 3.6 * v_clamped)
    lobe = 1.0 + 0.035 * math.sin(2.0 * theta + 1.1) * math.sin(math.pi * v_clamped)
    r = base_rad * rib * lobe
    return (r * math.cos(theta), y, r * math.sin(theta))


def egg_normal(v: float, theta: float) -> Vector:
    eps_v = 0.004
    eps_t = 0.015
    v0 = max(0.002, min(0.998, v))
    p = Vector(egg_surface(v0, theta))
    pv = Vector(egg_surface(min(0.999, v0 + eps_v), theta)) - Vector(egg_surface(max(0.001, v0 - eps_v), theta))
    pt = Vector(egg_surface(v0, theta + eps_t)) - Vector(egg_surface(v0, theta - eps_t))
    n = pt.cross(pv)
    if n.length < 1e-6:
        return Vector((0.0, 1.0 if v0 > 0.5 else -1.0, 0.0))
    n.normalize()
    # Ensure outward pointing from egg center (0, 2.5, 0)
    center_vec = p - Vector((0.0, 2.5, 0.0))
    if n.dot(center_vec) < 0:
        n = -n
    return n


def create_mesh_object_centered(
    name: str,
    verts_rbx: list[tuple[float, float, float]],
    faces: list[tuple[int, ...]],
    material,
    smooth: bool = True,
) -> bpy.types.Object:
    xs = [p[0] for p in verts_rbx]
    ys = [p[1] for p in verts_rbx]
    zs = [p[2] for p in verts_rbx]
    cx = 0.5 * (min(xs) + max(xs))
    cy = 0.5 * (min(ys) + max(ys))
    cz = 0.5 * (min(zs) + max(zs))

    local_verts = [rbx_to_blender((x - cx, y - cy, z - cz)) for (x, y, z) in verts_rbx]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(local_verts, [], faces)
    mesh.update()

    for poly in mesh.polygons:
        poly.use_smooth = smooth

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = rbx_to_blender((cx, cy, cz))
    if material is not None:
        obj.data.materials.append(material)
    return obj


def build_shell_mesh(mat_shell) -> bpy.types.Object:
    rings, slices = 22, 32
    verts: list[tuple[float, float, float]] = []
    for j in range(rings + 1):
        v = j / rings
        for i in range(slices):
            theta = (i / slices) * 2.0 * math.pi
            verts.append(egg_surface(v, theta))

    faces: list[tuple[int, int, int]] = []
    for j in range(rings):
        for i in range(slices):
            ni = (i + 1) % slices
            a = j * slices + i
            b = j * slices + ni
            c = (j + 1) * slices + i
            d = (j + 1) * slices + ni
            if j == 0:
                faces.append((a, c, d))
            elif j == rings - 1:
                faces.append((a, c, b))
            else:
                faces.append((a, c, b))
                faces.append((b, c, d))
    return create_mesh_object_centered("ShellMesh", verts, faces, mat_shell, smooth=True)


def build_tube_along_curve(
    points_rbx: list[Vector],
    radii: list[float],
    sides: int,
    cap_end: bool = True,
) -> tuple[list[tuple[float, float, float]], list[tuple[int, ...]]]:
    verts: list[tuple[float, float, float]] = []
    faces: list[tuple[int, ...]] = []
    n_pts = len(points_rbx)
    prev_normal = Vector((0.0, 1.0, 0.0))

    for idx, pt in enumerate(points_rbx):
        if idx == 0:
            tangent = (points_rbx[1] - points_rbx[0]).normalized()
        elif idx == n_pts - 1:
            tangent = (points_rbx[-1] - points_rbx[-2]).normalized()
        else:
            tangent = (points_rbx[idx + 1] - points_rbx[idx - 1]).normalized()
        if tangent.length < 1e-6:
            tangent = Vector((1.0, 0.0, 0.0))

        ref = prev_normal if abs(tangent.dot(prev_normal)) < 0.92 else Vector((0.0, 0.0, 1.0))
        binorm = tangent.cross(ref)
        if binorm.length < 1e-6:
            binorm = tangent.cross(Vector((1.0, 0.0, 0.0)))
        binorm.normalize()
        norm = binorm.cross(tangent).normalized()
        prev_normal = norm

        r = radii[idx]
        for s in range(sides):
            ang = (s / sides) * 2.0 * math.pi
            offset = (norm * math.cos(ang) + binorm * math.sin(ang)) * r
            p = pt + offset
            verts.append((p.x, max(0.0, p.y), p.z))

    for idx in range(n_pts - 1):
        for s in range(sides):
            ns = (s + 1) % sides
            a = idx * sides + s
            b = idx * sides + ns
            c = (idx + 1) * sides + s
            d = (idx + 1) * sides + ns
            faces.append((a, b, d, c))

    if cap_end and n_pts >= 2:
        faces.append(tuple(range(sides - 1, -1, -1)))
        base = (n_pts - 1) * sides
        faces.append(tuple(base + s for s in range(sides)))
    return verts, faces


def build_root_base(name: str, mat_root, count: int = 8) -> bpy.types.Object:
    all_verts: list[tuple[float, float, float]] = []
    all_faces: list[tuple[int, ...]] = []
    rng = random.Random(20261204)

    # Low fleshy collar ring gripping Y=0
    collar_seg = 24
    collar_pts = []
    for i in range(collar_seg):
        ang = (i / collar_seg) * 2.0 * math.pi
        r = 1.65 + 0.14 * math.sin(5 * ang)
        collar_pts.append(Vector((r * math.cos(ang), 0.18, r * math.sin(ang))))
    ring_sides = 6
    base_idx = len(all_verts)
    for i, pt in enumerate(collar_pts):
        ang = (i / collar_seg) * 2.0 * math.pi
        outward = Vector((math.cos(ang), 0.0, math.sin(ang)))
        up = Vector((0.0, 1.0, 0.0))
        for s in range(ring_sides):
            sa = (s / ring_sides) * 2.0 * math.pi
            p = pt + outward * (0.28 * math.cos(sa)) + up * (0.22 * math.sin(sa))
            all_verts.append((p.x, max(0.0, p.y), p.z))
    for i in range(collar_seg):
        ni = (i + 1) % collar_seg
        for s in range(ring_sides):
            ns = (s + 1) % ring_sides
            a = base_idx + i * ring_sides + s
            b = base_idx + i * ring_sides + ns
            c = base_idx + ni * ring_sides + s
            d = base_idx + ni * ring_sides + ns
            all_faces.append((a, c, d, b))

    # Radiating tendrils
    for k in range(count):
        base_ang = (k / count) * 2.0 * math.pi + rng.uniform(-0.14, 0.14)
        bend = rng.uniform(-0.28, 0.28)
        reach = rng.uniform(2.35, 2.95)
        steps = 6
        pts: list[Vector] = []
        rads: list[float] = []
        for s in range(steps):
            t = s / (steps - 1)
            ang = base_ang + bend * math.sin(t * math.pi * 0.85)
            rad_pos = 1.15 + (reach - 1.15) * t
            y = max(0.03, (1.0 - t) ** 1.35 * 0.85 + 0.05 * math.sin(t * math.pi))
            pts.append(Vector((rad_pos * math.cos(ang), y, rad_pos * math.sin(ang))))
            rads.append(0.28 * (1.0 - 0.72 * t))
        v, f = build_tube_along_curve(pts, rads, sides=6, cap_end=True)
        offset = len(all_verts)
        all_verts.extend(v)
        all_faces.extend(tuple(idx + offset for idx in face) for face in f)

    return create_mesh_object_centered(name, all_verts, all_faces, mat_root, smooth=True)


def build_inner_embryo(mat_embryo) -> bpy.types.Object:
    all_verts: list[tuple[float, float, float]] = []
    all_faces: list[tuple[int, ...]] = []

    # Curled spine + head
    spine_pts = [
        Vector((0.0, 1.35, 0.25)),
        Vector((0.05, 1.85, 0.55)),
        Vector((0.08, 2.48, 0.48)),
        Vector((0.04, 3.05, 0.12)),
        Vector((-0.02, 3.32, -0.35)),
        Vector((0.0, 2.95, -0.58)),
    ]
    spine_rads = [0.36, 0.56, 0.62, 0.48, 0.52, 0.38]
    v, f = build_tube_along_curve(spine_pts, spine_rads, sides=10, cap_end=True)
    all_verts.extend(v)
    all_faces.extend(f)

    # Curled clawed limbs (left & right upper + lower)
    limbs = [
        ([Vector((0.35, 2.65, 0.22)), Vector((0.68, 2.35, -0.22)), Vector((0.42, 1.95, -0.58))], [0.22, 0.18, 0.12]),
        ([Vector((-0.35, 2.65, 0.22)), Vector((-0.68, 2.32, -0.25)), Vector((-0.38, 1.92, -0.55))], [0.22, 0.18, 0.12]),
        ([Vector((0.30, 1.65, 0.20)), Vector((0.62, 1.50, -0.28)), Vector((0.28, 1.32, -0.48))], [0.24, 0.19, 0.13]),
        ([Vector((-0.30, 1.65, 0.20)), Vector((-0.60, 1.48, -0.26)), Vector((-0.26, 1.30, -0.45))], [0.24, 0.19, 0.13]),
    ]
    for pts, rads in limbs:
        lv, lf = build_tube_along_curve(pts, rads, sides=7, cap_end=True)
        off = len(all_verts)
        all_verts.extend(lv)
        all_faces.extend(tuple(idx + off for idx in face) for face in lf)

    return create_mesh_object_centered("InnerEmbryo", all_verts, all_faces, mat_embryo, smooth=True)


def add_crack_branch(
    all_verts: list[tuple[float, float, float]],
    all_faces: list[tuple[int, ...]],
    path_vt: list[tuple[float, float, float]],
) -> None:
    """Build a jagged raised glowing fissure densely hugging the egg shell surface."""
    if len(path_vt) < 2:
        return
    dense_vt: list[tuple[float, float, float]] = []
    sub_steps = 4
    for i in range(len(path_vt) - 1):
        v0, t0, w0 = path_vt[i]
        v1, t1, w1 = path_vt[i + 1]
        for s in range(sub_steps):
            frac = s / sub_steps
            dense_vt.append((v0 + (v1 - v0) * frac, t0 + (t1 - t0) * frac, w0 + (w1 - w0) * frac))
    dense_vt.append(path_vt[-1])

    n = len(dense_vt)
    base_idx = len(all_verts)
    for idx, (v, theta, half_w) in enumerate(dense_vt):
        p = Vector(egg_surface(v, theta))
        norm = egg_normal(v, theta)
        if idx == 0:
            v2, t2, _ = dense_vt[1]
            tang = (Vector(egg_surface(v2, t2)) - p).normalized()
        elif idx == n - 1:
            v1, t1, _ = dense_vt[idx - 1]
            tang = (p - Vector(egg_surface(v1, t1))).normalized()
        else:
            v1, t1, _ = dense_vt[idx - 1]
            v2, t2, _ = dense_vt[idx + 1]
            tang = (Vector(egg_surface(v2, t2)) - Vector(egg_surface(v1, t1))).normalized()
        side = tang.cross(norm)
        if side.length < 1e-6:
            side = Vector((1.0, 0.0, 0.0))
        side.normalize()

        # Thin raised wedge strip hugging the shell (+0.022 to +0.068 studs along normal)
        p_in_l = p - side * half_w + norm * 0.022
        p_in_r = p + side * half_w + norm * 0.022
        p_out_r = p + side * (half_w * 0.6) + norm * 0.068
        p_out_l = p - side * (half_w * 0.6) + norm * 0.068
        for pt in (p_in_l, p_in_r, p_out_r, p_out_l):
            all_verts.append((pt.x, pt.y, pt.z))

    for idx in range(n - 1):
        for s in range(4):
            ns = (s + 1) % 4
            a = base_idx + idx * 4 + s
            b = base_idx + idx * 4 + ns
            c = base_idx + (idx + 1) * 4 + s
            d = base_idx + (idx + 1) * 4 + ns
            all_faces.append((a, b, d, c))


def build_crack_stages(mat_crack) -> list[bpy.types.Object]:
    # 4 progressive surface-hugging jagged crack stages around the egg
    stage_branches: list[list[list[tuple[float, float, float]]]] = [
        # Stage 1: Front-upper jagged fissure + small fork
        [
            [(0.78, -1.52, 0.01), (0.70, -1.42, 0.055), (0.62, -1.62, 0.075), (0.53, -1.48, 0.06), (0.45, -1.58, 0.015)],
            [(0.62, -1.62, 0.04), (0.57, -1.88, 0.05), (0.49, -2.02, 0.015)],
        ],
        # Stage 2: Left-side branching lightning fissures
        [
            [(0.72, 2.65, 0.015), (0.61, 2.82, 0.065), (0.50, 2.58, 0.08), (0.39, 2.75, 0.065), (0.28, 2.55, 0.02)],
            [(0.50, 2.58, 0.045), (0.44, 2.24, 0.055), (0.35, 2.08, 0.015)],
        ],
        # Stage 3: Right-side & lower-front branching fissures
        [
            [(0.74, -0.18, 0.015), (0.63, 0.04, 0.068), (0.51, -0.15, 0.085), (0.38, 0.08, 0.065), (0.25, -0.08, 0.015)],
            [(0.51, -0.15, 0.045), (0.42, -0.48, 0.058), (0.32, -0.72, 0.02)],
            [(0.38, -1.35, 0.015), (0.30, -1.18, 0.06), (0.21, -1.38, 0.045), (0.14, -1.24, 0.015)],
        ],
        # Stage 4: Deep back + crown-to-base wrapping critical fissures
        [
            [(0.90, 1.12, 0.015), (0.78, 1.32, 0.07), (0.64, 1.05, 0.095), (0.48, 1.34, 0.085), (0.33, 1.08, 0.07), (0.18, 1.24, 0.02)],
            [(0.64, 1.05, 0.05), (0.56, 0.72, 0.065), (0.44, 0.48, 0.02)],
            [(0.86, -2.55, 0.015), (0.74, -2.35, 0.065), (0.60, -2.62, 0.085), (0.46, -2.42, 0.055), (0.34, -2.58, 0.015)],
        ],
    ]
    objs = []
    for idx, branches in enumerate(stage_branches, start=1):
        verts: list[tuple[float, float, float]] = []
        faces: list[tuple[int, ...]] = []
        for branch in branches:
            add_crack_branch(verts, faces, branch)
        objs.append(create_mesh_object_centered(f"CrackStage{idx}", verts, faces, mat_crack, smooth=False))
    return objs


def build_broken_debris(mat_shell) -> list[bpy.types.Object]:
    """Build 12 independent curved jagged eggshell shards with thickness."""
    rng = random.Random(20261205)
    shards: list[bpy.types.Object] = []
    rows = [
        (0.20, 0.45, 4),
        (0.45, 0.72, 4),
        (0.72, 0.94, 4),
    ]
    idx = 1
    for v_lo, v_hi, count in rows:
        for k in range(count):
            t_center = (k / count) * 2.0 * math.pi + rng.uniform(-0.2, 0.2)
            t_span = (2.0 * math.pi / count) * 0.56
            v_mid = 0.5 * (v_lo + v_hi)
            v_half = 0.5 * (v_hi - v_lo) * 0.88

            # Jagged polygon perimeter in (v, theta)
            n_edge = 7
            ring_vt: list[tuple[float, float]] = []
            for e in range(n_edge):
                ang = (e / n_edge) * 2.0 * math.pi
                jag = rng.uniform(0.72, 1.08)
                vv = max(0.06, min(0.96, v_mid + math.sin(ang) * v_half * jag))
                tt = t_center + math.cos(ang) * t_span * jag
                ring_vt.append((vv, tt))

            verts: list[tuple[float, float, float]] = []
            thickness = 0.16
            # Outer ring + outer center, Inner ring + inner center
            outer_pts = [Vector(egg_surface(v, t)) for (v, t) in ring_vt]
            inner_pts = [Vector(egg_surface(v, t)) - egg_normal(v, t) * thickness for (v, t) in ring_vt]
            c_out = Vector(egg_surface(v_mid, t_center))
            c_in = c_out - egg_normal(v_mid, t_center) * thickness

            for p in outer_pts:
                verts.append((p.x, p.y, p.z))
            verts.append((c_out.x, c_out.y, c_out.z))
            for p in inner_pts:
                verts.append((p.x, p.y, p.z))
            verts.append((c_in.x, c_in.y, c_in.z))

            c_out_idx = n_edge
            in_start = n_edge + 1
            c_in_idx = in_start + n_edge
            faces: list[tuple[int, ...]] = []
            for e in range(n_edge):
                ne = (e + 1) % n_edge
                # Outer fan
                faces.append((e, ne, c_out_idx))
                # Inner fan (reversed winding)
                faces.append((in_start + ne, in_start + e, c_in_idx))
                # Rim wall
                faces.append((e, in_start + e, in_start + ne, ne))

            shard = create_mesh_object_centered(f"Shard_{idx:02d}", verts, faces, mat_shell, smooth=False)
            shards.append(shard)
            idx += 1
    return shards


def build_hatched_debris(mat_shell, mat_root) -> list[bpy.types.Object]:
    """Build torn open lower eggshell cup + surviving root base."""
    rings, slices = 10, 28
    thickness = 0.18
    rng = random.Random(20261206)
    rim_v = [0.43 + 0.09 * math.sin(5 * (i / slices) * 2 * math.pi) + rng.uniform(-0.04, 0.05) for i in range(slices)]

    verts: list[tuple[float, float, float]] = []
    # Outer surface (rings+1 x slices), then inner surface (rings+1 x slices)
    for is_inner in (False, True):
        for j in range(rings + 1):
            frac = j / rings
            for i in range(slices):
                theta = (i / slices) * 2.0 * math.pi
                v = 0.0 + frac * rim_v[i]
                p = Vector(egg_surface(v, theta))
                n = egg_normal(v, theta)
                # Flare out torn rim slightly
                flare = (frac ** 2.4) * 0.24
                p = p + n * flare
                if is_inner:
                    p = p - n * thickness
                verts.append((p.x, max(0.02, p.y), p.z))

    stride = (rings + 1) * slices
    faces: list[tuple[int, ...]] = []
    for j in range(rings):
        for i in range(slices):
            ni = (i + 1) % slices
            a = j * slices + i
            b = j * slices + ni
            c = (j + 1) * slices + i
            d = (j + 1) * slices + ni
            faces.append((a, c, d, b))
            ia, ib, ic, id_ = stride + a, stride + b, stride + c, stride + d
            faces.append((ia, ib, id_, ic))
    # Torn rim cap
    top = rings * slices
    for i in range(slices):
        ni = (i + 1) % slices
        faces.append((top + i, stride + top + i, stride + top + ni, top + ni))

    cup = create_mesh_object_centered("HatchedShellBase", verts, faces, mat_shell, smooth=False)
    roots = build_root_base("HatchedRoots", mat_root, count=7)
    return [cup, roots]


def export_fbx(filename: str) -> dict:
    path = OUT / filename
    bpy.ops.export_scene.fbx(
        filepath=str(path),
        use_selection=False,
        object_types={"MESH"},
        axis_forward="-Z",
        axis_up="Y",
        apply_unit_scale=True,
        bake_space_transform=True,
        add_leaf_bones=False,
    )
    tri_count = 0
    names = []
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH":
            names.append(obj.name)
            for poly in obj.data.polygons:
                tri_count += max(1, len(poly.vertices) - 2)
    return {"file": filename, "objects": names, "triangles": tri_count}


def main() -> None:
    report = []

    # 1. MonsterEgg.fbx
    clear_scene()
    mat_shell = make_material("EggShellOrganic", (0.34, 0.14, 0.52, 0.82), roughness=0.28)
    mat_root = make_material("EggRootOrganic", (0.17, 0.07, 0.25, 1.0), roughness=0.72)
    mat_embryo = make_material("EggEmbryo", (0.14, 0.03, 0.22, 1.0), roughness=0.45, emission=0.35)
    mat_crack = make_material("EggCrackGlow", (1.0, 0.62, 0.18, 1.0), roughness=0.2, emission=3.5)

    build_shell_mesh(mat_shell)
    build_root_base("RootBase", mat_root, count=8)
    build_inner_embryo(mat_embryo)
    build_crack_stages(mat_crack)
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "MonsterEgg.blend"))
    report.append(export_fbx("MonsterEgg.fbx"))

    # 2. EggDebris_Broken.fbx
    clear_scene()
    mat_shard = make_material("EggShardOrganic", (0.38, 0.17, 0.56, 1.0), roughness=0.42)
    build_broken_debris(mat_shard)
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "EggDebris_Broken.blend"))
    report.append(export_fbx("EggDebris_Broken.fbx"))

    # 3. EggDebris_Hatched.fbx
    clear_scene()
    mat_cup = make_material("EggHatchedCup", (0.30, 0.11, 0.45, 1.0), roughness=0.38)
    mat_hroot = make_material("EggHatchedRoots", (0.17, 0.07, 0.25, 1.0), roughness=0.72)
    build_hatched_debris(mat_cup, mat_hroot)
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "EggDebris_Hatched.blend"))
    report.append(export_fbx("EggDebris_Hatched.fbx"))

    (OUT / "mesh_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
