"""Build final stylized Roblox 2.0 faceted first-person arms with detailed 5-finger weapon-grip hand.

Style (confirmed by user):
  - Authentic Roblox 2.0 sleek tapered low-poly faceted silhouette (flat-shaded crisp chamfers)
  - Dark charcoal-blue workwear sleeve + angled deep indigo-purple wrist bracer
  - Dual inlaid subtle cyan + magenta neon accent trim rings matching NeonContractDistrict
  - Detailed 5-finger faceted geometric weapon-grip hand:
      * Sculpted trapezoidal palm with C-channel grip recess (fits Gun* 0.275-0.40 & WoodStick 0.24)
      * Independent forward-curved Index finger poised on trigger
      * Middle / Ring / Pinky articulated 3-segment faceted blocks curling in staggered C-grip
      * Articulated 2-segment faceted Thumb closing naturally over the inner grip face

Run:
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Gameplay/build_first_person_arms.py
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Models/FirstPersonArms"
CACHE_DIR = ROOT / ".cache/first_person_arms"

OUT_DIR.mkdir(parents=True, exist_ok=True)
CACHE_DIR.mkdir(parents=True, exist_ok=True)

ARM_X = 1.15
SHOULDER_Z = 2.60
UPPER_LEN = 1.24
LOWER_LEN = 1.12

UPPER_TOP_Z = SHOULDER_Z + 0.06
UPPER_CENTER_Z = UPPER_TOP_Z - UPPER_LEN * 0.50
LOWER_TOP_Z = UPPER_TOP_Z - UPPER_LEN + 0.08
LOWER_CENTER_Z = LOWER_TOP_Z - LOWER_LEN * 0.50


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_material(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float = 0.36,
    metallic: float = 0.0,
    emission: tuple[float, float, float, float] | None = None,
    emission_strength: float = 0.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if "Coat Weight" in bsdf.inputs and emission_strength == 0.0:
            bsdf.inputs["Coat Weight"].default_value = 0.16
            bsdf.inputs["Coat Roughness"].default_value = 0.28
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = emission
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    mat.diffuse_color = color
    return mat


def add_beveled_block_to_bmesh(
    target_bm: bmesh.types.BMesh,
    size: tuple[float, float, float],
    matrix: Matrix,
    bevel_offset: float,
    taper_top: tuple[float, float] = (1.0, 1.0),
    taper_bottom: tuple[float, float] = (1.0, 1.0),
    shear_z_by_x: float = 0.0,
) -> None:
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    for v in bm.verts:
        if v.co.z > 0.0:
            v.co.x *= taper_top[0]
            v.co.y *= taper_top[1]
        else:
            v.co.x *= taper_bottom[0]
            v.co.y *= taper_bottom[1]
        if abs(shear_z_by_x) > 1e-6:
            v.co.z += v.co.x * shear_z_by_x

    max_safe = min(size[0], size[1], size[2]) * 0.24
    bmesh.ops.bevel(
        bm,
        geom=bm.edges[:],
        offset=min(bevel_offset, max_safe),
        segments=1,
        profile=0.5,
        affect="EDGES",
        clamp_overlap=True,
    )
    bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    vert_map = {v: target_bm.verts.new(v.co) for v in bm.verts}
    for f in bm.faces:
        target_bm.faces.new([vert_map[v] for v in f.verts])
    bm.free()


def finalize_bmesh(
    bm: bmesh.types.BMesh,
    name: str,
    mat: bpy.types.Material,
    col: bpy.types.Collection,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = False
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    col.objects.link(obj)
    return obj


def make_faceted_block(
    name: str,
    size: tuple[float, float, float],
    loc: tuple[float, float, float],
    mat: bpy.types.Material,
    bevel_offset: float,
    taper_top: tuple[float, float] = (1.0, 1.0),
    taper_bottom: tuple[float, float] = (1.0, 1.0),
    rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
    shear_z_by_x: float = 0.0,
    collection: bpy.types.Collection | None = None,
) -> bpy.types.Object:
    bm = bmesh.new()
    add_beveled_block_to_bmesh(
        bm,
        size=size,
        matrix=Matrix.Identity(4),
        bevel_offset=bevel_offset,
        taper_top=taper_top,
        taper_bottom=taper_bottom,
        shear_z_by_x=shear_z_by_x,
    )
    obj = finalize_bmesh(bm, name, mat, collection or bpy.context.scene.collection)
    obj.location = loc
    obj.rotation_euler = rot_euler
    return obj


def add_articulated_finger(
    bm: bmesh.types.BMesh,
    base_pos: Vector,
    seg_lengths: list[float],
    seg_widths: list[tuple[float, float]],
    curl_angles_deg: list[float],
    splay_y_deg: float,
    yaw_z_deg: float = 0.0,
) -> None:
    """Build a crisp articulated geometric faceted finger (flat-chamfered phalanges).

    Local frame for RIGHT hand:
      - Rest extends downward along -Z
      - Positive curl bends inward toward -X (inner palm / wrapping around weapon grip)
      - Forward (thumb/trigger side) is -Y
    """
    cur_pos = base_pos.copy()
    cum_curl = 0.0
    splay_rad = math.radians(splay_y_deg)
    yaw_mat = Matrix.Rotation(math.radians(yaw_z_deg), 4, "Z")

    for i, length in enumerate(seg_lengths):
        cum_curl += math.radians(curl_angles_deg[i])
        # Direction vector in right-hand local space
        local_dir = Vector((-math.sin(cum_curl), math.sin(splay_rad) * (0.35 if i > 0 else 0.8), -math.cos(cum_curl))).normalized()
        direction = (yaw_mat.to_3x3() @ local_dir).normalized()

        sx, sy = seg_widths[i]
        # Slight overlap at joint for solid Roblox toy articulation (no thin gaps)
        overlap = 0.025 if i > 0 else 0.032
        actual_len = length + overlap
        seg_center = cur_pos + direction * (length * 0.5 - overlap * 0.15)

        # Build rotation matrix aligning local -Z with direction
        quat = Vector((0.0, 0.0, -1.0)).rotation_difference(direction)
        mat = Matrix.Translation(seg_center) @ quat.to_matrix().to_4x4()

        tip_taper = (0.86, 0.86) if i == len(seg_lengths) - 1 else (0.94, 0.94)
        add_beveled_block_to_bmesh(
            bm,
            size=(sx, sy, actual_len),
            matrix=mat,
            bevel_offset=min(sx, sy) * 0.24,
            taper_top=(1.02, 1.02),
            taper_bottom=tip_taper,
        )
        cur_pos = cur_pos + direction * length


def build_right_hand_mesh(
    cx: float,
    cy: float,
    hand_top_z: float,
    mat_skin: bpy.types.Material,
    col: bpy.types.Collection,
) -> bpy.types.Object:
    """Build detailed Roblox 2.0 faceted 5-finger weapon-grip hand."""
    bm = bmesh.new()

    # 1. Main sculpted palm block (slightly cupped on inner -X side for weapon grip)
    palm_h = 0.44
    palm_cz = hand_top_z - palm_h * 0.50
    add_beveled_block_to_bmesh(
        bm,
        size=(0.30, 0.56, palm_h),
        matrix=Matrix.Translation(Vector((cx + 0.06, cy, palm_cz))) @ Matrix.Rotation(math.radians(-4.0), 4, "Y"),
        bevel_offset=0.068,
        taper_top=(0.94, 0.90),
        taper_bottom=(1.04, 1.03),
    )

    # 2. Knuckle ridge armor-like faceted bevel bar across bottom-outer edge (crisp hand silhouette)
    knuckle_z = hand_top_z - palm_h + 0.03
    add_beveled_block_to_bmesh(
        bm,
        size=(0.24, 0.58, 0.14),
        matrix=Matrix.Translation(Vector((cx + 0.08, cy, knuckle_z))),
        bevel_offset=0.042,
        taper_top=(0.96, 0.96),
        taper_bottom=(0.96, 0.96),
    )

    # 3. Thenar thumb muscle pad on front-inner palm (-Y, -X)
    add_beveled_block_to_bmesh(
        bm,
        size=(0.22, 0.22, 0.26),
        matrix=Matrix.Translation(Vector((cx - 0.04, cy - 0.19, hand_top_z - 0.19))) @ Matrix.Rotation(math.radians(22.0), 4, "X"),
        bevel_offset=0.052,
        taper_top=(0.92, 0.92),
        taper_bottom=(0.88, 0.88),
    )

    # 4. Five articulated geometric faceted fingers
    # Index finger: extended slightly forward & curved in trigger-ready pose!
    add_articulated_finger(
        bm,
        base_pos=Vector((cx + 0.06, cy - 0.205, knuckle_z - 0.01)),
        seg_lengths=[0.22, 0.16, 0.115],
        seg_widths=[(0.128, 0.124), (0.116, 0.112), (0.104, 0.100)],
        curl_angles_deg=[14.0, 26.0, 28.0],
        splay_y_deg=-8.0,
    )

    # Middle finger: balanced C-grip curve fitting 0.28 weapon handle cleanly
    add_articulated_finger(
        bm,
        base_pos=Vector((cx + 0.065, cy - 0.065, knuckle_z - 0.025)),
        seg_lengths=[0.23, 0.17, 0.12],
        seg_widths=[(0.132, 0.128), (0.120, 0.116), (0.106, 0.102)],
        curl_angles_deg=[24.0, 44.0, 38.0],
        splay_y_deg=-1.0,
    )

    # Ring finger: slightly tighter natural cascade
    add_articulated_finger(
        bm,
        base_pos=Vector((cx + 0.06, cy + 0.072, knuckle_z - 0.015)),
        seg_lengths=[0.215, 0.16, 0.112],
        seg_widths=[(0.124, 0.120), (0.112, 0.108), (0.098, 0.095)],
        curl_angles_deg=[28.0, 46.0, 40.0],
        splay_y_deg=2.0,
    )

    # Pinky finger: compact natural lock at bottom of grip
    add_articulated_finger(
        bm,
        base_pos=Vector((cx + 0.05, cy + 0.200, knuckle_z + 0.010)),
        seg_lengths=[0.175, 0.13, 0.098],
        seg_widths=[(0.106, 0.102), (0.096, 0.092), (0.084, 0.082)],
        curl_angles_deg=[32.0, 48.0, 42.0],
        splay_y_deg=4.5,
    )

    # Thumb: robust 2-segment faceted wedge sweeping across front-inner grip to lock handle
    thumb_base = Vector((cx - 0.09, cy - 0.22, hand_top_z - 0.22))
    thumb_seg1_dir = Vector((-0.50, -0.58, -0.64)).normalized()
    thumb_seg1_len = 0.22
    t1_c = thumb_base + thumb_seg1_dir * (thumb_seg1_len * 0.5)
    t1_q = Vector((0.0, 0.0, -1.0)).rotation_difference(thumb_seg1_dir)
    add_beveled_block_to_bmesh(
        bm,
        size=(0.155, 0.165, thumb_seg1_len + 0.03),
        matrix=Matrix.Translation(t1_c) @ t1_q.to_matrix().to_4x4(),
        bevel_offset=0.038,
        taper_top=(1.02, 1.02),
        taper_bottom=(0.90, 0.90),
    )

    thumb_j1 = thumb_base + thumb_seg1_dir * thumb_seg1_len
    thumb_seg2_dir = Vector((-0.62, 0.50, -0.60)).normalized()
    thumb_seg2_len = 0.18
    t2_c = thumb_j1 + thumb_seg2_dir * (thumb_seg2_len * 0.5)
    t2_q = Vector((0.0, 0.0, -1.0)).rotation_difference(thumb_seg2_dir)
    add_beveled_block_to_bmesh(
        bm,
        size=(0.135, 0.145, thumb_seg2_len + 0.03),
        matrix=Matrix.Translation(t2_c) @ t2_q.to_matrix().to_4x4(),
        bevel_offset=0.034,
        taper_top=(0.98, 0.98),
        taper_bottom=(0.82, 0.82),
    )

    return finalize_bmesh(bm, "RightHand_Skin", mat_skin, col)


def build_right_arm(
    col: bpy.types.Collection,
    mats: dict[str, bpy.types.Material],
) -> list[bpy.types.Object]:
    created: list[bpy.types.Object] = []
    cx = ARM_X
    cy = 0.0

    # 1. RightUpperArm_Sleeve
    created.append(
        make_faceted_block(
            "RightUpperArm_Sleeve",
            size=(0.82, 0.80, 1.24),
            loc=(cx, cy, UPPER_CENTER_Z),
            mat=mats["sleeve"],
            bevel_offset=0.16,
            taper_top=(0.94, 0.94),
            taper_bottom=(0.84, 0.82),
            collection=col,
        )
    )

    # 2. RightLowerArm_Sleeve
    fore_sleeve_h = 0.78
    fore_sleeve_cz = LOWER_TOP_Z - fore_sleeve_h * 0.50
    created.append(
        make_faceted_block(
            "RightLowerArm_Sleeve",
            size=(0.72, 0.70, fore_sleeve_h),
            loc=(cx, cy, fore_sleeve_cz),
            mat=mats["sleeve"],
            bevel_offset=0.14,
            taper_top=(0.96, 0.96),
            taper_bottom=(0.84, 0.82),
            collection=col,
        )
    )

    # 3. RightLowerArm_Bracer (angled indigo-purple wrist guard)
    bracer_cz = fore_sleeve_cz - fore_sleeve_h * 0.50 - 0.14
    bracer_slope = -0.14
    created.append(
        make_faceted_block(
            "RightLowerArm_Bracer",
            size=(0.70, 0.66, 0.38),
            loc=(cx, cy, bracer_cz),
            mat=mats["cuff"],
            bevel_offset=0.075,
            taper_top=(1.02, 1.00),
            taper_bottom=(0.88, 0.86),
            shear_z_by_x=bracer_slope,
            collection=col,
        )
    )

    # 4. RightLowerArm_NeonTop (cyan inlaid trim)
    created.append(
        make_faceted_block(
            "RightLowerArm_NeonTop",
            size=(0.715, 0.675, 0.050),
            loc=(cx, cy, bracer_cz + 0.125),
            mat=mats["neon_cyan"],
            bevel_offset=0.012,
            taper_top=(1.00, 1.00),
            taper_bottom=(0.97, 0.97),
            shear_z_by_x=bracer_slope,
            collection=col,
        )
    )

    # 5. RightLowerArm_NeonBottom (magenta inlaid trim)
    created.append(
        make_faceted_block(
            "RightLowerArm_NeonBottom",
            size=(0.650, 0.612, 0.048),
            loc=(cx, cy, bracer_cz - 0.115),
            mat=mats["neon_mag"],
            bevel_offset=0.011,
            taper_top=(1.00, 1.00),
            taper_bottom=(0.97, 0.97),
            shear_z_by_x=bracer_slope,
            collection=col,
        )
    )

    # 6. RightLowerArm_WristSkin (cleanly meets sculpted palm top)
    wrist_cz = bracer_cz - 0.21
    created.append(
        make_faceted_block(
            "RightLowerArm_WristSkin",
            size=(0.40, 0.48, 0.22),
            loc=(cx + 0.03, cy, wrist_cz),
            mat=mats["skin"],
            bevel_offset=0.075,
            taper_top=(1.04, 1.00),
            taper_bottom=(0.96, 1.02),
            collection=col,
        )
    )

    # 7. RightHand_Skin (detailed 5-finger articulated faceted weapon-grip hand)
    created.append(build_right_hand_mesh(cx, cy, wrist_cz - 0.05, mats["skin"], col))
    return created


def mirror_to_left_arm(
    right_objs: list[bpy.types.Object],
    col: bpy.types.Collection,
) -> list[bpy.types.Object]:
    bpy.context.view_layer.update()
    left_objs: list[bpy.types.Object] = []
    for robj in right_objs:
        lname = robj.name.replace("Right", "Left", 1)
        bm = bmesh.new()
        bm.from_mesh(robj.data)
        bmesh.ops.transform(bm, matrix=robj.matrix_world, verts=bm.verts)
        bmesh.ops.scale(bm, vec=Vector((-1.0, 1.0, 1.0)), verts=bm.verts)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        center = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
        bmesh.ops.translate(bm, vec=-center, verts=bm.verts)

        lmesh = bpy.data.meshes.new(lname)
        bm.to_mesh(lmesh)
        bm.free()
        for poly in lmesh.polygons:
            poly.use_smooth = False

        lobj = bpy.data.objects.new(lname, lmesh)
        lobj.location = center
        for mat in robj.data.materials:
            lobj.data.materials.append(mat)
        col.objects.link(lobj)
        left_objs.append(lobj)
    return left_objs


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
    assert meshes, "No meshes imported from FirstPersonArms.fbx"

    total_tris = 0
    parts: list[dict] = []
    tri_by_name: dict[str, int] = {}
    for obj in sorted(meshes, key=lambda o: o.name):
        mesh = obj.data
        assert len(mesh.vertices) > 0, f"Empty mesh {obj.name}"
        tris = sum(max(1, len(p.vertices) - 2) for p in mesh.polygons)
        total_tris += tris
        tri_by_name[obj.name] = tris
        xs, ys, zs = [], [], []
        for v in mesh.vertices:
            wp = obj.matrix_world @ v.co
            assert all(math.isfinite(c) for c in wp), f"Non-finite vertex in {obj.name}"
            xs.append(wp.x)
            ys.append(wp.y)
            zs.append(wp.z)
        parts.append(
            {
                "name": obj.name,
                "triangles": tris,
                "sizeXYZ": [
                    round(max(xs) - min(xs), 4),
                    round(max(ys) - min(ys), 4),
                    round(max(zs) - min(zs), 4),
                ],
                "minZ": round(min(zs), 4),
                "maxZ": round(max(zs), 4),
            }
        )

    right_names = [n for n in tri_by_name if n.startswith("Right")]
    part_by_name = {p["name"]: p for p in parts}
    for rname in right_names:
        lname = rname.replace("Right", "Left", 1)
        assert lname in tri_by_name, f"Missing symmetric partner {lname}"
        assert tri_by_name[rname] == tri_by_name[lname], f"Triangle mismatch {rname} vs {lname}"
        assert abs(part_by_name[rname]["minZ"] - part_by_name[lname]["minZ"]) < 1e-3, f"Z mismatch {rname} vs {lname}"
        assert abs(part_by_name[rname]["maxZ"] - part_by_name[lname]["maxZ"]) < 1e-3, f"Z mismatch {rname} vs {lname}"

    right_tris = sum(tri_by_name[n] for n in right_names)
    assert right_tris <= 1800, f"Single arm exceeds budget: {right_tris}"
    assert total_tris <= 3600, f"Total arms exceed budget: {total_tris}"

    report = {
        "fbx": fbx_path.name,
        "style": "roblox_2_0_faceted_5finger_weapon_grip",
        "totalTriangles": total_tris,
        "singleArmTriangles": right_tris,
        "partCount": len(parts),
        "symmetryOk": True,
        "parts": parts,
    }
    for p in (OUT_DIR / "qa_report.json", CACHE_DIR / "qa_report.json"):
        p.write_text(json.dumps(report, indent=2), encoding="utf-8")
    return report


def setup_studio(scene: bpy.types.Scene) -> None:
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 32
    try:
        scene.cycles.use_denoising = True
    except Exception:
        pass
    scene.render.resolution_x = 640
    scene.render.resolution_y = 640
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("StudioWorld")
    bg = world.node_tree.nodes.get("Background")
    if bg is not None:
        bg.inputs["Color"].default_value = (0.06, 0.065, 0.12, 1.0)
        bg.inputs["Strength"].default_value = 0.72
    scene.world = world

    lights = [
        ("Key", (2.6, -3.5, 3.2), (0.6, 0.0, 0.6), 360.0, 3.0, (1.0, 0.96, 0.92)),
        ("Fill", (-3.0, -2.5, 2.0), (0.6, 0.0, 0.6), 240.0, 3.8, (0.80, 0.88, 1.0)),
        ("Rim", (0.5, 3.4, 2.8), (0.6, 0.0, 0.6), 300.0, 2.8, (0.98, 0.74, 1.0)),
    ]
    for name, loc, tgt, energy, size, col in lights:
        bpy.ops.object.light_add(type="AREA", location=loc)
        l = bpy.context.object
        l.name = name
        l.data.energy = energy
        l.data.shape = "DISK"
        l.data.size = size
        l.data.color = col
        l.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


def add_render_only_gun_prop() -> list[bpy.types.Object]:
    """Create a stylized blaster handle (0.26 x 0.30 grip matching Gun*) ONLY for grip QA rendering."""
    mat_gun = make_material("_RefGun", (0.14, 0.16, 0.22, 1.0), roughness=0.35, metallic=0.45)
    mat_glow = make_material("_RefGunGlow", (0.06, 0.85, 1.0, 1.0), roughness=0.2, emission=(0.06, 0.85, 1.0, 1.0), emission_strength=2.2)

    cx = ARM_X - 0.19
    cy = 0.03
    grip_z = -0.34
    objs = []
    # Blaster grip nestled cleanly inside the 5-finger C-grip cavity (zero clipping)
    objs.append(make_faceted_block("_RefGrip", (0.24, 0.28, 0.78), (cx, cy + 0.03, grip_z - 0.04), mat_gun, bevel_offset=0.038, rot_euler=(0, math.radians(-4), 0)))
    # Blaster barrel positioned horizontally in front of thumb & index trigger finger
    objs.append(make_faceted_block("_RefBarrel", (0.30, 1.48, 0.34), (cx, cy - 0.42, grip_z + 0.36), mat_gun, bevel_offset=0.045))
    objs.append(make_faceted_block("_RefBarrelStrip", (0.33, 0.92, 0.065), (cx, cy - 0.54, grip_z + 0.42), mat_glow, bevel_offset=0.015))
    return objs


def render_4views(blend_path: Path) -> None:
    bpy.ops.wm.open_mainfile(filepath=str(blend_path))
    scene = bpy.context.scene
    setup_studio(scene)

    bpy.ops.object.camera_add()
    cam = bpy.context.object
    scene.camera = cam

    def shoot(path: Path, loc: tuple[float, float, float], tgt: tuple[float, float, float], lens: float = 42.0) -> None:
        cam.data.type = "PERSP"
        cam.data.lens = lens
        cam.location = loc
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)

    # 1. Front 3/4 view (both arms)
    shoot(CACHE_DIR / "arms_grip_front.png", (1.75, -3.95, 1.95), (0.0, 0.0, 1.15), lens=39.0)
    # 2. Inner palm close-up (verify C-grip cavity, 4 curled fingers + trigger index + thumb)
    shoot(CACHE_DIR / "arms_grip_palm.png", (ARM_X - 1.38, -0.78, -0.10), (ARM_X - 0.02, -0.02, -0.08), lens=48.0)
    # 3. Outer/back hand close-up (verify knuckles, faceted finger separation & dual-neon bracer)
    shoot(CACHE_DIR / "arms_grip_back.png", (ARM_X + 1.25, -0.95, 0.12), (ARM_X + 0.02, -0.02, 0.02), lens=48.0)

    # 4. Weapon-in-hand grip QA shot (renders blaster handle sitting inside sculpted 5-finger grip!)
    prop_objs = add_render_only_gun_prop()
    shoot(CACHE_DIR / "arms_grip_weapon.png", (ARM_X - 1.48, -1.65, 0.25), (ARM_X - 0.06, -0.20, 0.02), lens=40.0)
    for o in prop_objs:
        bpy.data.objects.remove(o, do_unlink=True)


def main() -> None:
    clear_scene()
    scene = bpy.context.scene
    col = bpy.data.collections.new("FirstPersonArms")
    scene.collection.children.link(col)

    mats = {
        "skin": make_material("Mat_Skin", (0.85, 0.61, 0.43, 1.0), roughness=0.35),
        "sleeve": make_material("Mat_Sleeve", (0.075, 0.088, 0.145, 1.0), roughness=0.40),
        "cuff": make_material("Mat_Cuff", (0.14, 0.09, 0.34, 1.0), roughness=0.36),
        "neon_cyan": make_material("Mat_NeonCyan", (0.06, 0.85, 1.0, 1.0), roughness=0.20, emission=(0.08, 0.88, 1.0, 1.0), emission_strength=3.0),
        "neon_mag": make_material("Mat_NeonMag", (0.95, 0.16, 0.85, 1.0), roughness=0.20, emission=(0.95, 0.16, 0.85, 1.0), emission_strength=2.6),
    }

    right_objs = build_right_arm(col, mats)
    mirror_to_left_arm(right_objs, col)

    blend_path = OUT_DIR / "FirstPersonArms.blend"
    fbx_path = OUT_DIR / "FirstPersonArms.fbx"
    report = export_and_qa(blend_path, fbx_path)
    print("QA_REPORT:", json.dumps(report, indent=2))

    render_4views(blend_path)


if __name__ == "__main__":
    main()
