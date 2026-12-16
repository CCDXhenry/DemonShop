"""Generate CustomerCash 3D stylized cash bundle (texture, Blend, FBX, QA, 4-view render).

Reference: HUD money icon (icon_money_m, rbxassetid://76908476505154).
Run:
  python Tools/Gameplay/build_customer_cash_mesh.py --step texture
  D:\\blender-5.4.0\\blender-5.4.0\\blender.exe --background --python Tools/Gameplay/build_customer_cash_mesh.py
  python Tools/Gameplay/build_customer_cash_mesh.py --step stitch
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import sys

try:
    import bpy
    import bmesh
    from mathutils import Euler, Vector
    IN_BLENDER = True
except ImportError:
    IN_BLENDER = False

if not IN_BLENDER:
    from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "Assets/Models/CustomerCash"
OUT_DIR.mkdir(parents=True, exist_ok=True)

TEX_PATH = OUT_DIR / "CustomerCash_Albedo.png"
BLEND_PATH = OUT_DIR / "CustomerCash.blend"
FBX_PATH = OUT_DIR / "CustomerCash.fbx"
QA_PATH = OUT_DIR / "mesh_report.json"
PREVIEW_PATH = OUT_DIR / "preview_4views.png"


def generate_albedo_texture(path: Path) -> None:
    """Draw a high-resolution cartoon cash bundle albedo atlas matching icon_money_m."""
    size = 2048
    img = Image.new("RGBA", (size, size), (71, 152, 40, 255))
    draw = ImageDraw.Draw(img)

    # Note: PIL coordinates have (0,0) at top-left, while Blender UV (0,0) is bottom-left.
    # Helper converts normalized UV box (u0, v0, u1, v1) in [0,1] (v=0 bottom) to pixel rect.
    def uv_rect(u0: float, v0: float, u1: float, v1: float) -> tuple[int, int, int, int]:
        x0 = round(u0 * size)
        x1 = round(u1 * size)
        y0 = round((1.0 - v1) * size)
        y1 = round((1.0 - v0) * size)
        return (x0, y0, x1, y1)

    def uv_pt(u: float, v: float) -> tuple[float, float]:
        return (u * size, (1.0 - v) * size)

    # ------------------------------------------------------------------
    # Region A: Bill Top & Bottom face [u: 0.04..0.96, v: 0.44..0.96]
    # ------------------------------------------------------------------
    au0, av0, au1, av1 = 0.04, 0.44, 0.96, 0.96
    aw = au1 - au0
    ah = av1 - av0

    # Outer saturated green fill (with bleed past UV edges)
    draw.rectangle(uv_rect(0.0, 0.40, 1.0, 1.0), fill=(88, 184, 50, 255))

    # Subtle outer darker rim near perimeter
    draw.rounded_rectangle(
        uv_rect(au0 + 0.015 * aw, av0 + 0.025 * ah, au1 - 0.015 * aw, av1 - 0.025 * ah),
        radius=round(0.08 * size),
        fill=(88, 184, 50, 255),
        outline=(64, 146, 34, 255),
        width=18,
    )

    # Light yellow-green inner face
    ix0, iy0, ix1, iy1 = uv_rect(
        au0 + 0.075 * aw, av0 + 0.13 * ah, au1 - 0.075 * aw, av1 - 0.13 * ah
    )
    draw.rounded_rectangle(
        (ix0, iy0, ix1, iy1),
        radius=round(0.055 * size),
        fill=(166, 232, 86, 255),
        outline=(70, 158, 40, 255),
        width=26,
    )

    # Classic notched corners inside the inner frame (matching icon_money_m)
    corner_r = round(0.068 * aw * size)
    for cx_norm, cy_norm in [
        (au0 + 0.075 * aw, av0 + 0.13 * ah),
        (au1 - 0.075 * aw, av0 + 0.13 * ah),
        (au0 + 0.075 * aw, av1 - 0.13 * ah),
        (au1 - 0.075 * aw, av1 - 0.13 * ah),
    ]:
        cx, cy = uv_pt(cx_norm, cy_norm)
        draw.ellipse(
            (cx - corner_r, cy - corner_r, cx + corner_r, cy + corner_r),
            fill=(88, 184, 50, 255),
            outline=(70, 158, 40, 255),
            width=22,
        )

    # Re-paint outer green border outside inner frame so corner circles are cleanly clipped inward
    draw.rectangle(uv_rect(0.0, 0.40, au0 + 0.075 * aw, 1.0), fill=(88, 184, 50, 255))
    draw.rectangle(uv_rect(au1 - 0.075 * aw, 0.40, 1.0, 1.0), fill=(88, 184, 50, 255))
    draw.rectangle(uv_rect(0.0, av1 - 0.13 * ah, 1.0, 1.0), fill=(88, 184, 50, 255))
    draw.rectangle(uv_rect(0.0, 0.40, 1.0, av0 + 0.13 * ah), fill=(88, 184, 50, 255))
    # Crisp outer inner-frame outline on top
    draw.rounded_rectangle(
        (ix0, iy0, ix1, iy1),
        radius=round(0.045 * size),
        outline=(70, 158, 40, 255),
        width=26,
    )

    # Star medallion placed on the left field (matching icon_money_m layout next to the band)
    mc_x, mc_y = uv_pt(au0 + 0.31 * aw, (av0 + av1) * 0.5)
    med_r = round(0.145 * aw * size)
    draw.ellipse(
        (mc_x - med_r, mc_y - med_r, mc_x + med_r, mc_y + med_r),
        fill=(72, 160, 42, 255),
    )

    star_pts = []
    outer_r = med_r * 0.68
    inner_r = med_r * 0.33
    for k in range(10):
        ang = -math.pi * 0.5 + k * (math.pi / 5.0)
        r = outer_r if k % 2 == 0 else inner_r
        star_pts.append((mc_x + math.cos(ang) * r, mc_y + math.sin(ang) * r))
    draw.polygon(star_pts, fill=(166, 232, 86, 255))

    # ------------------------------------------------------------------
    # Region B: Bill Sides [u: 0.00..1.00, v: 0.20..0.38]
    # ------------------------------------------------------------------
    draw.rectangle(uv_rect(0.0, 0.20, 1.0, 0.38), fill=(72, 154, 42, 255))
    # Darker edge shading at top & bottom of each bill side for crisp layer separation
    draw.rectangle(uv_rect(0.0, 0.20, 1.0, 0.24), fill=(46, 108, 25, 255))
    draw.rectangle(uv_rect(0.0, 0.34, 1.0, 0.38), fill=(46, 108, 25, 255))
    draw.rectangle(uv_rect(0.0, 0.265, 1.0, 0.315), fill=(96, 194, 54, 255))

    # ------------------------------------------------------------------
    # Region C: Gold Waist Band [u: 0.00..1.00, v: 0.00..0.18]
    # ------------------------------------------------------------------
    draw.rectangle(uv_rect(0.0, 0.00, 1.0, 0.18), fill=(255, 212, 68, 255))
    # Slightly warmer amber-orange shading along band edges & sides
    draw.rectangle(uv_rect(0.0, 0.00, 1.0, 0.03), fill=(232, 152, 26, 255))
    draw.rectangle(uv_rect(0.0, 0.15, 1.0, 0.18), fill=(232, 152, 26, 255))
    draw.rectangle(uv_rect(0.0, 0.03, 1.0, 0.045), fill=(246, 178, 38, 255))
    draw.rectangle(uv_rect(0.0, 0.135, 1.0, 0.15), fill=(246, 178, 38, 255))

    final_img = img.resize((1024, 1024), Image.Resampling.LANCZOS)
    final_img.save(path, "PNG")


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in list(bpy.data.meshes):
        if block.users == 0:
            bpy.data.meshes.remove(block)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)
    for img in list(bpy.data.images):
        if img.users == 0:
            bpy.data.images.remove(img)


def rbx_to_blender(p: tuple[float, float, float]) -> tuple[float, float, float]:
    """Convert Roblox Y-up (-Z forward) coordinates to Blender Z-up before FBX export."""
    x, y, z = p
    return (x, -z, y)


def rounded_rect_loop(half_x: float, half_z: float, radius: float, segs_per_corner: int = 3) -> list[tuple[float, float]]:
    """Return 2D CCW perimeter points (x, z) of a rounded rectangle centered at (0,0)."""
    r = min(radius, half_x * 0.45, half_z * 0.45)
    corners = [
        (half_x - r, half_z - r, 0.0),
        (-(half_x - r), half_z - r, math.pi * 0.5),
        (-(half_x - r), -(half_z - r), math.pi),
        (half_x - r, -(half_z - r), math.pi * 1.5),
    ]
    pts: list[tuple[float, float]] = []
    for cx, cz, start_ang in corners:
        for s in range(segs_per_corner + 1):
            ang = start_ang + (math.pi * 0.5) * (s / segs_per_corner)
            pts.append((cx + math.cos(ang) * r, cz + math.sin(ang) * r))
    return pts


def add_bill_to_bmesh(
    bm: bmesh.types.BMesh,
    uv_layer: bmesh.types.BMLayerItem,
    center_y: float,
    offset_x: float,
    offset_z: float,
    yaw_rad: float,
    length_x: float,
    width_z: float,
    height_y: float,
    corner_r: float = 0.08,
    bevel_xz: float = 0.022,
    bevel_y: float = 0.022,
) -> None:
    """Append one chamfered rounded bill prism with UV-mapped top/bottom/side regions."""
    outer_pts = rounded_rect_loop(length_x * 0.5, width_z * 0.5, corner_r, segs_per_corner=3)
    inner_pts = rounded_rect_loop(
        length_x * 0.5 - bevel_xz,
        width_z * 0.5 - bevel_xz,
        max(0.02, corner_r - bevel_xz),
        segs_per_corner=3,
    )
    n = len(outer_pts)
    hy = height_y * 0.5

    rot = Euler((0.0, 0.0, yaw_rad), "XYZ").to_matrix().to_4x4()

    def to_world_bl(x: float, y: float, z: float) -> Vector:
        # Subtle lengthwise paper wave
        wave = 0.008 * math.sin((x / (length_x * 0.5)) * math.pi)
        bx, by, bz = rbx_to_blender((x, y + wave, z))
        v = rot @ Vector((bx, by, bz))
        return Vector((v.x + offset_x, v.y - offset_z, v.z + center_y))

    ring_top_in = [bm.verts.new(to_world_bl(x, hy, z)) for x, z in inner_pts]
    ring_top_out = [bm.verts.new(to_world_bl(x, hy - bevel_y, z)) for x, z in outer_pts]
    ring_bot_out = [bm.verts.new(to_world_bl(x, -hy + bevel_y, z)) for x, z in outer_pts]
    ring_bot_in = [bm.verts.new(to_world_bl(x, -hy, z)) for x, z in inner_pts]

    def face_uv(x: float, z: float) -> tuple[float, float]:
        u = 0.04 + ((x / length_x) + 0.5) * 0.92
        v = 0.44 + ((z / width_z) + 0.5) * 0.52
        return (u, v)

    # Top and bottom flat faces (mapped to Region A)
    top_face = bm.faces.new(ring_top_in)
    for loop, (x, z) in zip(top_face.loops, inner_pts):
        loop[uv_layer].uv = face_uv(x, z)

    bot_face = bm.faces.new(list(reversed(ring_bot_in)))
    for loop, (x, z) in zip(bot_face.loops, reversed(inner_pts)):
        loop[uv_layer].uv = face_uv(-x, z)

    # Perimeter strips
    for i in range(n):
        j = (i + 1) % n
        u0 = i / n
        u1 = (i + 1) / n

        # Top chamfer (mapped to Region A edge)
        f_tc = bm.faces.new([ring_top_in[j], ring_top_in[i], ring_top_out[i], ring_top_out[j]])
        tc_coords = [inner_pts[j], inner_pts[i], outer_pts[i], outer_pts[j]]
        for loop, (px, pz) in zip(f_tc.loops, tc_coords):
            loop[uv_layer].uv = face_uv(px, pz)

        # Vertical side (mapped to Region B)
        f_sd = bm.faces.new([ring_top_out[j], ring_top_out[i], ring_bot_out[i], ring_bot_out[j]])
        sd_uvs = [(u1, 0.36), (u0, 0.36), (u0, 0.22), (u1, 0.22)]
        for loop, uv in zip(f_sd.loops, sd_uvs):
            loop[uv_layer].uv = uv

        # Bottom chamfer (mapped to Region A edge)
        f_bc = bm.faces.new([ring_bot_out[j], ring_bot_out[i], ring_bot_in[i], ring_bot_in[j]])
        bc_coords = [outer_pts[j], outer_pts[i], inner_pts[i], inner_pts[j]]
        for loop, (px, pz) in zip(f_bc.loops, bc_coords):
            loop[uv_layer].uv = face_uv(-px, pz)


def add_band_to_bmesh(
    bm: bmesh.types.BMesh,
    uv_layer: bmesh.types.BMLayerItem,
    center_x: float,
    band_x: float,
    half_z: float,
    half_y: float,
    thickness: float = 0.024,
    bevel_x: float = 0.016,
) -> None:
    """Append a slightly puffed rounded-rectangle gold waist band around the 3 bills."""
    section = rounded_rect_loop(half_y + thickness, half_z + thickness, 0.085, segs_per_corner=3)
    m = len(section)
    hx = band_x * 0.5
    hx_in = hx - bevel_x

    rings_x = [center_x - hx_in, center_x - hx, center_x + hx, center_x + hx_in]
    rings_scale = [1.0, 0.975, 0.975, 1.0]
    rings_verts: list[list[bmesh.types.BMVert]] = []

    for rx, sc in zip(rings_x, rings_scale):
        verts = []
        for sy, sz in section:
            p = rbx_to_blender((rx, sy * sc, sz * sc))
            verts.append(bm.verts.new(p))
        rings_verts.append(verts)

    inner_section = rounded_rect_loop(half_y - 0.015, half_z - 0.015, 0.05, segs_per_corner=3)
    ring_l_inner = [bm.verts.new(rbx_to_blender((center_x - hx_in, sy, sz))) for sy, sz in inner_section]
    ring_r_inner = [bm.verts.new(rbx_to_blender((center_x + hx_in, sy, sz))) for sy, sz in inner_section]

    v_map = [0.02, 0.04, 0.14, 0.16]
    for r_idx in range(3):
        ra = rings_verts[r_idx]
        rb = rings_verts[r_idx + 1]
        va, vb = v_map[r_idx], v_map[r_idx + 1]
        for i in range(m):
            j = (i + 1) % m
            f = bm.faces.new([ra[i], ra[j], rb[j], rb[i]])
            u0, u1 = i / m, (i + 1) / m
            for loop, uv in zip(f.loops, [(u0, va), (u1, va), (u1, vb), (u0, vb)]):
                loop[uv_layer].uv = uv

    # Side walls tucked into the bills (mapped to darker gold border)
    for i in range(m):
        j = (i + 1) % m
        fl = bm.faces.new([ring_l_inner[i], ring_l_inner[j], rings_verts[0][j], rings_verts[0][i]])
        for loop in fl.loops:
            loop[uv_layer].uv = (0.5, 0.015)

        fr = bm.faces.new([rings_verts[3][i], rings_verts[3][j], ring_r_inner[j], ring_r_inner[i]])
        for loop in fr.loops:
            loop[uv_layer].uv = (0.5, 0.165)


def build_cash_model() -> bpy.types.Object:
    clear_scene()

    mesh = bpy.data.meshes.new("CustomerCashMesh")
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    # 3 stacked bills (slight micro-offsets matching icon_money_m's playful stack)
    bill_len = 1.24
    bill_wid = 0.68
    bill_h = 0.112
    layers = [
        (-0.108, -0.014, -0.010, -0.025),
        (0.000, 0.000, 0.000, 0.015),
        (0.108, 0.014, 0.010, -0.015),
    ]
    for cy, ox, oz, yaw in layers:
        add_bill_to_bmesh(
            bm,
            uv_layer,
            center_y=cy,
            offset_x=ox,
            offset_z=oz,
            yaw_rad=yaw,
            length_x=bill_len,
            width_z=bill_wid,
            height_y=bill_h,
        )

    # Gold waist band wrapping all 3 bills (slightly right of center so star medallion shines on left)
    add_band_to_bmesh(
        bm,
        uv_layer,
        center_x=0.14,
        band_x=0.28,
        half_z=bill_wid * 0.5 + 0.012,
        half_y=0.108 + bill_h * 0.5,
        thickness=0.026,
        bevel_x=0.016,
    )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    sharp_edges = [
        e for e in bm.edges
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(32.0)
    ]
    if sharp_edges:
        bmesh.ops.split_edges(bm, edges=sharp_edges)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("CustomerCash", mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    # Flat/crisp cartoon shading with smooth curved corners via auto-smooth / sharp angles
    for poly in mesh.polygons:
        poly.use_smooth = True

    # Material with packed albedo image
    mat = bpy.data.materials.new("CustomerCashMat")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
    if bsdf is None:
        nt.nodes.clear()
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        out = nt.nodes.new("ShaderNodeOutputMaterial")
    elif out is None:
        out = nt.nodes.new("ShaderNodeOutputMaterial")
    tex_node = nt.nodes.new("ShaderNodeTexImage")
    img = bpy.data.images.load(str(TEX_PATH))
    img.pack()
    tex_node.image = img
    nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.42
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.35
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    mesh.materials.append(mat)
    return obj


def export_and_qa(obj: bpy.types.Object) -> dict:
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH))
    bpy.ops.export_scene.fbx(
        filepath=str(FBX_PATH),
        use_selection=True,
        apply_scale_options="FBX_SCALE_ALL",
        path_mode="COPY",
        embed_textures=True,
        mesh_smooth_type="FACE",
        add_leaf_bones=False,
    )

    # Re-import FBX to verify clean topology, triangle budget, bounds, and NaN/Inf
    clear_scene()
    bpy.ops.import_scene.fbx(filepath=str(FBX_PATH))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert len(meshes) == 1, f"Expected 1 mesh in FBX, got {len(meshes)}"
    imp = meshes[0]
    m = imp.data
    tris = sum(max(1, len(p.vertices) - 2) for p in m.polygons)
    assert 100 <= tris <= 1000, f"Triangle count {tris} outside [100, 1000]"

    mins = Vector((math.inf, math.inf, math.inf))
    maxs = Vector((-math.inf, -math.inf, -math.inf))
    for v in m.vertices:
        wp = imp.matrix_world @ v.co
        assert all(math.isfinite(c) for c in wp), "Non-finite vertex detected"
        for idx in range(3):
            mins[idx] = min(mins[idx], wp[idx])
            maxs[idx] = max(maxs[idx], wp[idx])

    size = maxs - mins
    report = {
        "fbx": FBX_PATH.name,
        "triangles": tris,
        "vertices": len(m.vertices),
        "blenderSize": [round(size.x, 4), round(size.y, 4), round(size.z, 4)],
        "blenderMin": [round(mins.x, 4), round(mins.y, 4), round(mins.z, 4)],
        "blenderMax": [round(maxs.x, 4), round(maxs.y, 4), round(maxs.z, 4)],
    }
    QA_PATH.write_text(json.dumps(report, indent=2), encoding="utf-8")
    return report


def render_4views() -> None:
    bpy.ops.wm.open_mainfile(filepath=str(BLEND_PATH))
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.render.resolution_x = 400
    scene.render.resolution_y = 400
    scene.render.resolution_percentage = 100

    if scene.world is None:
        scene.world = bpy.data.worlds.new("PreviewWorld")
    scene.world.use_nodes = False
    scene.world.color = (0.14, 0.16, 0.20)

    for location, energy, size in [
        ((3.0, -3.5, 4.0), 320, 3.0),
        ((-3.0, 2.5, 3.5), 220, 3.0),
        ((0.0, 0.0, -4.0), 180, 3.0),
    ]:
        bpy.ops.object.light_add(type="AREA", location=location)
        light = bpy.context.object
        light.data.energy = energy
        light.data.shape = "DISK"
        light.data.size = size
        light.rotation_euler = (Vector((0, 0, 0)) - light.location).to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.camera_add()
    cam = bpy.context.object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 1.85
    scene.camera = cam

    views = [
        ("top", (0.0, -0.02, 4.0)),
        ("side", (0.0, -4.0, 0.15)),
        ("iso_front", (2.4, -2.6, 2.2)),
        ("iso_back", (-2.4, 2.6, -2.0)),
    ]
    for name, loc in views:
        cam.location = loc
        cam.rotation_euler = (Vector((0, 0, 0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        p = OUT_DIR / f"_tmp_{name}.png"
        scene.render.filepath = str(p)
        bpy.ops.render.render(write_still=True)


def stitch_4views() -> None:
    names = ["top", "side", "iso_front", "iso_back"]
    sheet = Image.new("RGBA", (800, 800), (30, 34, 42, 255))
    offsets = [(0, 0), (400, 0), (0, 400), (400, 400)]
    for name, (ox, oy) in zip(names, offsets):
        p = OUT_DIR / f"_tmp_{name}.png"
        tile = Image.open(p).convert("RGBA")
        sheet.paste(tile, (ox, oy))
        p.unlink(missing_ok=True)
    sheet.save(PREVIEW_PATH, "PNG")


def main() -> None:
    if IN_BLENDER:
        assert TEX_PATH.is_file(), f"Missing {TEX_PATH}; run --step texture first"
        obj = build_cash_model()
        report = export_and_qa(obj)
        render_4views()
        print(json.dumps(report, indent=2))
        return

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--step", choices=["texture", "stitch"], required=True)
    args = parser.parse_args()
    if args.step == "texture":
        generate_albedo_texture(TEX_PATH)
        print(f"Generated {TEX_PATH}")
    elif args.step == "stitch":
        stitch_4views()
        print(f"Stitched {PREVIEW_PATH}")


if __name__ == "__main__":
    main()
