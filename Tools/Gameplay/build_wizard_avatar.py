"""Build the final stylized Roblox 2.0 faceted Wizard Avatar (Concept A + 4-palette showcase).

Architecture for seamless Roblox R15 integration:
  - Standard R15 proportions (feet at Z=0, ankle/knee/hip/waist/shoulder/elbow/wrist/neck aligned)
  - Each visual part is cleanly prefixed with its target R15 bone:
      Head_*, UpperTorso_*, LowerTorso_*,
      LeftUpperArm_*, LeftLowerArm_*, LeftHand_*,
      RightUpperArm_*, RightLowerArm_*, RightHand_*,
      LeftUpperLeg_*, LeftLowerLeg_*, LeftFoot_*,
      RightUpperLeg_*, RightLowerLeg_*, RightFoot_*
  - Color role suffixes enable instant server-side 4-palette swapping in Roblox:
      *_Robe, *_Cloak, *_Trim, *_Glow, *_Leather, *_Gold, *_Pants, *_Shadow, *_Hand
  - Features the confirmed Roblox 2.0 faceted 5-finger hand (symmetric left/right).

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Gameplay/build_wizard_avatar.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Models/WizardAvatar"
CACHE_DIR = ROOT / ".cache/wizard_avatar"
OUT_DIR.mkdir(parents=True, exist_ok=True)
CACHE_DIR.mkdir(parents=True, exist_ok=True)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float = 0.52,
    metallic: float = 0.0,
    emission: tuple[float, float, float, float] | None = None,
    emission_strength: float = 0.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = emission
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    mat.diffuse_color = color
    return mat


def add_beveled_box(
    bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    matrix: Matrix,
    bevel: float = 0.07,
    taper_top: tuple[float, float] = (1.0, 1.0),
    taper_bot: tuple[float, float] = (1.0, 1.0),
    shift_top: tuple[float, float] = (0.0, 0.0),
) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    bmesh.ops.scale(tmp, vec=Vector(size), verts=tmp.verts)
    for v in tmp.verts:
        if v.co.z > 0.0:
            v.co.x = v.co.x * taper_top[0] + shift_top[0]
            v.co.y = v.co.y * taper_top[1] + shift_top[1]
        else:
            v.co.x *= taper_bot[0]
            v.co.y *= taper_bot[1]
    bmesh.ops.bevel(
        tmp,
        geom=tmp.edges[:],
        offset=min(bevel, min(size) * 0.24),
        segments=1,
        profile=0.5,
        affect="EDGES",
        clamp_overlap=True,
    )
    bmesh.ops.transform(tmp, matrix=matrix, verts=tmp.verts)
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    vmap = {v: bm.verts.new(v.co) for v in tmp.verts}
    for f in tmp.faces:
        bm.faces.new([vmap[v] for v in f.verts])
    tmp.free()


def add_cone(
    bm: bmesh.types.BMesh,
    r_bot: float,
    r_top: float,
    height: float,
    matrix: Matrix,
    segments: int = 10,
    shift_top: tuple[float, float] = (0.0, 0.0),
) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cone(
        tmp,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r_bot,
        radius2=r_top,
        depth=height,
    )
    for v in tmp.verts:
        if v.co.z > 0.0:
            v.co.x += shift_top[0]
            v.co.y += shift_top[1]
    bmesh.ops.transform(tmp, matrix=matrix, verts=tmp.verts)
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    vmap = {v: bm.verts.new(v.co) for v in tmp.verts}
    for f in tmp.faces:
        bm.faces.new([vmap[v] for v in f.verts])
    tmp.free()


def make_mat_euler(loc: tuple[float, float, float], rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> Matrix:
    rx, ry, rz = (math.radians(a) for a in rot_deg)
    return Matrix.Translation(Vector(loc)) @ Matrix.Rotation(rz, 4, "Z") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rx, 4, "X")


def finalize_mesh(bm: bmesh.types.BMesh, name: str, mat: bpy.types.Material, col: bpy.types.Collection) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    center = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    bmesh.ops.translate(bm, vec=-center, verts=bm.verts)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = False
    obj = bpy.data.objects.new(name, mesh)
    obj.location = center
    obj.data.materials.append(mat)
    col.objects.link(obj)
    return obj


def make_single_box_obj(
    name: str,
    size: tuple[float, float, float],
    loc: tuple[float, float, float],
    mat: bpy.types.Material,
    col: bpy.types.Collection,
    bevel: float = 0.08,
    taper_top: tuple[float, float] = (1.0, 1.0),
    taper_bot: tuple[float, float] = (1.0, 1.0),
    rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> bpy.types.Object:
    bm = bmesh.new()
    add_beveled_box(bm, size, make_mat_euler(loc, rot_deg), bevel=bevel, taper_top=taper_top, taper_bot=taper_bot)
    return finalize_mesh(bm, name, mat, col)


def add_faceted_finger(
    bm: bmesh.types.BMesh,
    base: Vector,
    lengths: list[float],
    widths: list[tuple[float, float]],
    curls_deg: list[float],
    splay_y_deg: float,
    side: int,
) -> None:
    """Build articulated faceted Roblox 2.0 finger. side=+1 for Right (+X), -1 for Left (-X)."""
    cur = base.copy()
    cum = 0.0
    splay = math.radians(splay_y_deg)
    for i, ln in enumerate(lengths):
        cum += math.radians(curls_deg[i])
        # Curl inward toward body center (-side * X)
        d = Vector((-side * math.sin(cum), math.sin(splay) * (0.4 if i > 0 else 0.8), -math.cos(cum))).normalized()
        sx, sy = widths[i]
        ov = 0.018 if i > 0 else 0.025
        c = cur + d * (ln * 0.5 - ov * 0.15)
        q = Vector((0.0, 0.0, -1.0)).rotation_difference(d)
        add_beveled_box(
            bm,
            (sx, sy, ln + ov),
            Matrix.Translation(c) @ q.to_matrix().to_4x4(),
            bevel=min(sx, sy) * 0.24,
            taper_top=(1.0, 1.0),
            taper_bot=(0.86, 0.86) if i == len(lengths) - 1 else (0.95, 0.95),
        )
        cur = cur + d * ln


def build_hand(side: int, cx: float, top_z: float, mat: bpy.types.Material, col: bpy.types.Collection) -> bpy.types.Object:
    """Build crisp faceted 5-finger gloved hand (compact weapon-ready C-grip)."""
    prefix = "RightHand" if side == 1 else "LeftHand"
    bm = bmesh.new()
    # Palm
    add_beveled_box(bm, (0.28, 0.48, 0.36), make_mat_euler((cx, 0.0, top_z - 0.18)), bevel=0.06, taper_top=(0.94, 0.92), taper_bot=(1.02, 1.02))
    kz = top_z - 0.34
    # Index (trigger-poised slightly forward/-Y)
    add_faceted_finger(bm, Vector((cx, -0.17, kz)), [0.16, 0.11, 0.08], [(0.105, 0.102), (0.095, 0.092), (0.086, 0.084)], [12, 22, 24], -6, side)
    # Middle
    add_faceted_finger(bm, Vector((cx, -0.05, kz - 0.01)), [0.17, 0.12, 0.085], [(0.108, 0.105), (0.098, 0.095), (0.088, 0.085)], [22, 36, 32], -1, side)
    # Ring
    add_faceted_finger(bm, Vector((cx, 0.07, kz)), [0.155, 0.11, 0.08], [(0.102, 0.098), (0.092, 0.090), (0.082, 0.080)], [25, 38, 34], 2, side)
    # Pinky
    add_faceted_finger(bm, Vector((cx, 0.18, kz + 0.02)), [0.125, 0.095, 0.07], [(0.088, 0.085), (0.080, 0.078), (0.072, 0.070)], [28, 40, 36], 5, side)
    # Thumb
    tb = Vector((cx - side * 0.11, -0.19, top_z - 0.18))
    d1 = Vector((-side * 0.48, -0.56, -0.67)).normalized()
    q1 = Vector((0, 0, -1)).rotation_difference(d1)
    add_beveled_box(bm, (0.125, 0.132, 0.19), Matrix.Translation(tb + d1 * 0.08) @ q1.to_matrix().to_4x4(), bevel=0.03, taper_bot=(0.9, 0.9))
    tj = tb + d1 * 0.16
    d2 = Vector((-side * 0.56, 0.48, -0.67)).normalized()
    q2 = Vector((0, 0, -1)).rotation_difference(d2)
    add_beveled_box(bm, (0.11, 0.115, 0.15), Matrix.Translation(tj + d2 * 0.06) @ q2.to_matrix().to_4x4(), bevel=0.028, taper_bot=(0.82, 0.82))
    return finalize_mesh(bm, f"{prefix}_Hand", mat, col)


def build_wizard_avatar(col: bpy.types.Collection, mats: dict[str, bpy.types.Material]) -> None:
    """Build full DemonShop Shadow Alchemy Apprentice (standard R15 vertical bone alignment, feet at Z=0)."""
    # ---- LEGS & FEET (Feet bottom Z = 0.00) ----
    for side in (-1, 1):
        p = "Right" if side == 1 else "Left"
        lx = side * 0.48
        # Foot: boot + sole + folded trim cuff
        bm_foot = bmesh.new()
        add_beveled_box(bm_foot, (0.64, 0.92, 0.14), make_mat_euler((lx, -0.12, 0.07)), bevel=0.035)
        add_beveled_box(bm_foot, (0.60, 0.80, 0.40), make_mat_euler((lx, -0.05, 0.30)), bevel=0.08, taper_top=(0.94, 0.90))
        finalize_mesh(bm_foot, f"{p}Foot_Leather", mats["leather"], col)
        make_single_box_obj(f"{p}Foot_Trim", (0.70, 0.72, 0.17), (lx, -0.02, 0.54), mats["trim"], col, bevel=0.045)

        # LowerLeg (ankle Z=0.55 -> knee Z=1.35)
        make_single_box_obj(f"{p}LowerLeg_Pants", (0.58, 0.60, 0.82), (lx, 0.0, 0.96), mats["pants"], col, bevel=0.11, taper_top=(1.04, 1.04), taper_bot=(0.92, 0.92))
        # UpperLeg (knee Z=1.35 -> hip Z=2.12)
        make_single_box_obj(f"{p}UpperLeg_Pants", (0.66, 0.68, 0.84), (lx, 0.0, 1.72), mats["pants"], col, bevel=0.12, taper_bot=(0.90, 0.90))

    # ---- LOWER TORSO (pelvis, belt, glowing potion bottle, leather pouch) ----
    make_single_box_obj("LowerTorso_Robe", (1.82, 1.12, 0.76), (0.0, 0.0, 2.02), mats["robe"], col, bevel=0.14, taper_top=(0.86, 0.88), taper_bot=(1.08, 1.08))
    make_single_box_obj("LowerTorso_Trim", (1.94, 1.20, 0.12), (0.0, 0.0, 1.68), mats["trim"], col, bevel=0.03)
    make_single_box_obj("LowerTorso_Belt_Leather", (1.68, 1.04, 0.24), (0.0, 0.0, 2.38), mats["leather"], col, bevel=0.045)
    make_single_box_obj("LowerTorso_Buckle_Gold", (0.44, 0.16, 0.28), (0.0, -0.52, 2.38), mats["gold"], col, bevel=0.045)
    make_single_box_obj("LowerTorso_BeltGem_Glow", (0.20, 0.10, 0.14), (0.0, -0.58, 2.38), mats["glow"], col, bevel=0.02)

    # Belt potion bottle (right hip, cleanly hanging OUTSIDE robe skirt)
    pot_pos = (0.82, -0.58, 2.04)
    bm_pot = bmesh.new()
    add_cone(bm_pot, 0.17, 0.14, 0.26, make_mat_euler(pot_pos, (8.0, 14.0, 0.0)), segments=8)
    finalize_mesh(bm_pot, "LowerTorso_Potion_Glow", mats["glow"], col)
    bm_neck = bmesh.new()
    add_cone(bm_neck, 0.08, 0.09, 0.12, make_mat_euler((pot_pos[0], pot_pos[1], pot_pos[2] + 0.17), (8.0, 14.0, 0.0)), segments=8)
    add_beveled_box(bm_neck, (0.12, 0.12, 0.08), make_mat_euler((pot_pos[0], pot_pos[1], pot_pos[2] + 0.25), (8.0, 14.0, 0.0)), bevel=0.02)
    finalize_mesh(bm_neck, "LowerTorso_PotionCap_Leather", mats["leather"], col)

    # Belt pouch (left hip, cleanly hanging OUTSIDE robe skirt)
    make_single_box_obj("LowerTorso_Pouch_Leather", (0.34, 0.26, 0.34), (-0.84, -0.46, 2.08), mats["leather"], col, bevel=0.06, rot_deg=(0, -10, 15))
    make_single_box_obj("LowerTorso_PouchClasp_Gold", (0.14, 0.08, 0.10), (-0.86, -0.59, 2.14), mats["gold"], col, bevel=0.02)

    # ---- UPPER TORSO (robe, tabard, scarf, shoulder cape, cloak clasp) ----
    make_single_box_obj("UpperTorso_Robe", (1.76, 1.04, 1.32), (0.0, 0.0, 3.08), mats["robe"], col, bevel=0.16, taper_top=(1.04, 1.02), taper_bot=(0.86, 0.88))
    bm_trim = bmesh.new()
    add_beveled_box(bm_trim, (0.58, 0.14, 1.24), make_mat_euler((0.0, -0.50, 3.02)), bevel=0.03)
    add_beveled_box(bm_trim, (1.42, 1.12, 0.36), make_mat_euler((0.0, -0.02, 3.72)), bevel=0.09)
    add_beveled_box(bm_trim, (0.38, 0.16, 0.90), make_mat_euler((-0.36, -0.56, 3.22), (-8, 6, 8)), bevel=0.05)
    finalize_mesh(bm_trim, "UpperTorso_Scarf_Trim", mats["trim"], col)

    bm_cloak = bmesh.new()
    add_beveled_box(bm_cloak, (2.28, 1.34, 0.54), make_mat_euler((0.0, 0.08, 3.56)), bevel=0.12, taper_top=(0.76, 0.82), taper_bot=(1.04, 1.02))
    add_beveled_box(bm_cloak, (1.68, 0.24, 1.78), make_mat_euler((0.0, 0.62, 2.70), (10, 0, 0)), bevel=0.08, taper_top=(0.82, 0.90), taper_bot=(1.12, 1.00))
    finalize_mesh(bm_cloak, "UpperTorso_Cloak", mats["cloak"], col)

    make_single_box_obj("UpperTorso_Clasp_Gold", (0.38, 0.18, 0.38), (0.0, -0.54, 3.58), mats["gold"], col, bevel=0.06, rot_deg=(0, 0, 45))
    make_single_box_obj("UpperTorso_ClaspGem_Glow", (0.18, 0.12, 0.18), (0.0, -0.60, 3.58), mats["glow"], col, bevel=0.03, rot_deg=(0, 0, 45))

    # ---- ARMS & HANDS (pure vertical rest pose so R15 Motor6D & animations bind perfectly!) ----
    for side in (-1, 1):
        p = "Right" if side == 1 else "Left"
        ax = side * 1.34
        # UpperArm (shoulder Z=3.62 -> elbow Z=2.66)
        make_single_box_obj(f"{p}UpperArm_Robe", (0.72, 0.72, 1.02), (ax, 0.0, 3.16), mats["robe"], col, bevel=0.13, taper_bot=(0.88, 0.88))
        # LowerArm bell-shaped flared wizard sleeve (elbow Z=2.72 -> cuff Z=2.04)
        make_single_box_obj(f"{p}LowerArm_Robe", (0.76, 0.76, 0.78), (ax, 0.0, 2.38), mats["robe"], col, bevel=0.12, taper_top=(0.80, 0.80), taper_bot=(1.06, 1.06))
        make_single_box_obj(f"{p}LowerArm_Trim", (0.82, 0.82, 0.16), (ax, 0.0, 2.02), mats["trim"], col, bevel=0.035)
        # Detailed Roblox 2.0 faceted 5-finger hand (wrist Z=2.04 -> fingers Z=1.42)
        build_hand(side, ax, 2.04, mats["shadow"], col)

    # ---- HEAD (shadow hood face, glowing cartoon eyes, bent pointy wizard hat) ----
    make_single_box_obj("Head_Shadow", (1.08, 1.06, 1.02), (0.0, 0.0, 4.30), mats["shadow"], col, bevel=0.22)
    bm_eyes = bmesh.new()
    add_beveled_box(bm_eyes, (0.20, 0.12, 0.30), make_mat_euler((-0.23, -0.52, 4.34)), bevel=0.045)
    add_beveled_box(bm_eyes, (0.20, 0.12, 0.30), make_mat_euler((0.23, -0.52, 4.34)), bevel=0.045)
    finalize_mesh(bm_eyes, "Head_Eyes_Glow", mats["glow"], col)

    # Iconic bent wizard hat (wide brim + curved tip)
    base_z = 4.78
    tilt = (-8.0, 4.0, 0.0)
    bm_hat = bmesh.new()
    add_cone(bm_hat, 1.38, 1.18, 0.14, make_mat_euler((0.0, 0.04, base_z), tilt), segments=10)
    add_cone(bm_hat, 0.74, 0.46, 0.72, make_mat_euler((0.0, 0.06, base_z + 0.56), (-2.0, 4.0, 0.0)), segments=8, shift_top=(0.0, 0.16))
    add_cone(bm_hat, 0.44, 0.16, 0.66, make_mat_euler((0.06, 0.38, base_z + 1.00), (36.0, 12.0, 0.0)), segments=8, shift_top=(0.08, 0.16))
    add_cone(bm_hat, 0.16, 0.03, 0.34, make_mat_euler((0.16, 0.72, base_z + 1.12), (72.0, 18.0, 0.0)), segments=8)
    finalize_mesh(bm_hat, "Head_Hat_Robe", mats["robe"], col)

    bm_band = bmesh.new()
    add_cone(bm_band, 0.78, 0.70, 0.24, make_mat_euler((0.0, 0.03, base_z + 0.16), tilt), segments=10)
    finalize_mesh(bm_band, "Head_HatBand_Trim", mats["trim"], col)

    make_single_box_obj("Head_HatBuckle_Gold", (0.34, 0.14, 0.26), (0.0, -0.71, base_z + 0.18), mats["gold"], col, bevel=0.04, rot_deg=tilt)
    make_single_box_obj("Head_HatGem_Glow", (0.16, 0.10, 0.14), (0.0, -0.76, base_z + 0.18), mats["glow"], col, bevel=0.025, rot_deg=tilt)


def export_and_qa(blend_path: Path, fbx_path: Path) -> dict:
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))
    bpy.ops.export_scene.fbx(
        filepath=str(fbx_path),
        use_selection=False,
        axis_forward="-Z",
        axis_up="Y",
        use_mesh_modifiers=True,
        apply_scale_options="FBX_SCALE_ALL",
        bake_space_transform=True,
    )

    clear_scene()
    bpy.ops.import_scene.fbx(filepath=str(fbx_path))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert meshes, "No meshes imported from WizardAvatar.fbx"

    total_tris = 0
    min_z = math.inf
    max_z = -math.inf
    parts = []
    for obj in sorted(meshes, key=lambda o: o.name):
        mesh = obj.data
        assert len(mesh.vertices) > 0, f"Empty mesh {obj.name}"
        tris = sum(max(1, len(p.vertices) - 2) for p in mesh.polygons)
        total_tris += tris
        for v in mesh.vertices:
            wp = obj.matrix_world @ v.co
            assert all(math.isfinite(c) for c in wp), f"Non-finite vertex in {obj.name}"
            min_z = min(min_z, wp.z)
            max_z = max(max_z, wp.z)
        parts.append({"name": obj.name, "triangles": tris})

    assert total_tris <= 6000, f"WizardAvatar exceeds 6000 tris budget: {total_tris}"
    report = {
        "fbx": fbx_path.name,
        "totalTriangles": total_tris,
        "partCount": len(parts),
        "minZ": round(min_z, 4),
        "maxZ": round(max_z, 4),
        "parts": parts,
    }
    for p in (OUT_DIR / "qa_report.json", CACHE_DIR / "qa_report.json"):
        p.write_text(json.dumps(report, indent=2), encoding="utf-8")
    return report


def setup_studio(res_x: int, res_y: int, loc: tuple[float, float, float], tgt: tuple[float, float, float], lens: float = 36.0) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    try:
        scene.cycles.use_denoising = True
    except Exception:
        pass
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("WizardWorld")
    bg = world.node_tree.nodes.get("Background")
    if bg is not None:
        bg.inputs["Color"].default_value = (0.06, 0.055, 0.11, 1.0)
        bg.inputs["Strength"].default_value = 0.78
    scene.world = world

    for name, lloc, ltgt, energy, size, col in [
        ("Key", (4.0, -5.0, 5.8), tgt, 480.0, 4.0, (1.0, 0.94, 0.86)),
        ("Fill", (-4.5, -3.5, 3.6), tgt, 300.0, 4.6, (0.78, 0.88, 1.0)),
        ("Rim", (0.5, 5.0, 5.2), tgt, 380.0, 3.6, (0.98, 0.78, 1.0)),
    ]:
        bpy.ops.object.light_add(type="AREA", location=lloc)
        l = bpy.context.object
        l.name = name
        l.data.energy = energy
        l.data.shape = "DISK"
        l.data.size = size
        l.data.color = col
        l.rotation_euler = (Vector(ltgt) - Vector(lloc)).to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.camera_add(location=loc)
    cam = bpy.context.object
    cam.data.type = "PERSP"
    cam.data.lens = lens
    cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam


def apply_palette(palette: dict[str, tuple[float, float, float, float]]) -> None:
    for mat_name, col in palette.items():
        mat = bpy.data.materials.get(mat_name)
        if not mat:
            continue
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = col
            if mat_name == "Mat_Glow":
                bsdf.inputs["Emission Color"].default_value = col
                bsdf.inputs["Emission Strength"].default_value = 3.0
        mat.diffuse_color = col


PALETTES = [
    ("Emerald", {"Mat_Robe": (0.09, 0.12, 0.34, 1.0), "Mat_Cloak": (0.14, 0.08, 0.30, 1.0), "Mat_Trim": (0.78, 0.56, 0.18, 1.0), "Mat_Glow": (0.10, 0.94, 0.68, 1.0)}),
    ("Crimson", {"Mat_Robe": (0.34, 0.06, 0.11, 1.0), "Mat_Cloak": (0.50, 0.09, 0.14, 1.0), "Mat_Trim": (0.86, 0.62, 0.18, 1.0), "Mat_Glow": (1.00, 0.72, 0.14, 1.0)}),
    ("Amethyst", {"Mat_Robe": (0.20, 0.08, 0.36, 1.0), "Mat_Cloak": (0.10, 0.08, 0.28, 1.0), "Mat_Trim": (0.80, 0.60, 0.24, 1.0), "Mat_Glow": (0.86, 0.28, 1.00, 1.0)}),
    ("Moss", {"Mat_Robe": (0.07, 0.22, 0.18, 1.0), "Mat_Cloak": (0.05, 0.14, 0.12, 1.0), "Mat_Trim": (0.82, 0.58, 0.20, 1.0), "Mat_Glow": (0.36, 0.96, 0.38, 1.0)}),
]


def render_4palettes_and_views(blend_path: Path) -> None:
    bpy.ops.wm.open_mainfile(filepath=str(blend_path))
    setup_studio(512, 640, (2.75, -9.2, 3.65), (0.0, 0.0, 3.05), lens=36.0)
    for name, pal in PALETTES:
        apply_palette(pal)
        bpy.context.scene.render.filepath = str(CACHE_DIR / f"wizard_pal_{name}.png")
        bpy.ops.render.render(write_still=True)

    # Restore default Emerald palette for close-up QA
    apply_palette(PALETTES[0][1])
    setup_studio(512, 512, (1.85, -3.9, 2.55), (0.95, 0.0, 2.05), lens=44.0)
    bpy.context.scene.render.filepath = str(CACHE_DIR / "wizard_hand_closeup.png")
    bpy.ops.render.render(write_still=True)


def main() -> None:
    clear_scene()
    col = bpy.data.collections.new("WizardAvatar")
    bpy.context.scene.collection.children.link(col)

    mats = {
        "robe": make_mat("Mat_Robe", PALETTES[0][1]["Mat_Robe"], roughness=0.56),
        "cloak": make_mat("Mat_Cloak", PALETTES[0][1]["Mat_Cloak"], roughness=0.58),
        "trim": make_mat("Mat_Trim", PALETTES[0][1]["Mat_Trim"], roughness=0.40, metallic=0.42),
        "glow": make_mat("Mat_Glow", PALETTES[0][1]["Mat_Glow"], roughness=0.20, emission=PALETTES[0][1]["Mat_Glow"], emission_strength=3.0),
        "gold": make_mat("Mat_Gold", (0.82, 0.58, 0.16, 1.0), roughness=0.30, metallic=0.82),
        "leather": make_mat("Mat_Leather", (0.22, 0.12, 0.06, 1.0), roughness=0.52),
        "pants": make_mat("Mat_Pants", (0.055, 0.058, 0.095, 1.0), roughness=0.60),
        "shadow": make_mat("Mat_Shadow", (0.028, 0.024, 0.052, 1.0), roughness=0.62),
    }

    build_wizard_avatar(col, mats)
    blend_path = OUT_DIR / "WizardAvatar.blend"
    fbx_path = OUT_DIR / "WizardAvatar.fbx"
    report = export_and_qa(blend_path, fbx_path)
    print("QA_REPORT:", json.dumps(report, indent=2))
    render_4palettes_and_views(blend_path)


if __name__ == "__main__":
    main()
