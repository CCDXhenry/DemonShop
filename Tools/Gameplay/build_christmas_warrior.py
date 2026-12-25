"""Blender 5.4, run in background with --factory-startup --python-exit-code 1."""
import sys
import json
import math
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_wizard_avatar as rig

NAME = "ChristmasWarriorAvatar"
OUT = rig.ROOT / "Assets/Models" / NAME
OUT.mkdir(exist_ok=True)
rig.OUT_DIR = rig.CACHE_DIR = OUT
rig.clear_scene()
bpy.context.preferences.filepaths.save_version = 0
col = bpy.context.scene.collection
colors = dict(Pine="125537", Ruby="c31028", Berry="93162a", Snow="fff7ed",
              Brass="ffb633", Steel="c8d2ed", Iron="77839d", Skin="ffc22a",
              Ink="201522", Hair="602819", Chestnut="883b1b", Hide="703921",
              Boot="40241e", Cocoa="502f28")
mats = {k:rig.make_mat(k, tuple((c/255)**2.2 for c in bytes.fromhex(v))+(1,),
                       metallic=.52 if k in ("Brass","Steel","Iron") else 0)
        for k,v in colors.items()}
groups = {}


def mesh(key):
    if key not in groups:
        groups[key] = bmesh.new()
    return groups[key]


def box(key, pos, size, angle=0, bevel=.045, taper=1):
    rig.add_beveled_box(mesh(key), size, rig.make_mat_euler(pos,(0,angle,0)),
                        bevel=bevel, taper_top=(taper,taper))


def loft(key, rings, n=12, power=1):
    # Tilted elliptical cross sections along the folded cap and swept locks.
    bm = mesh(key)
    prev = None
    for x,y,z,w,d,tilt in rings:
        a = math.radians(tilt)
        row = []
        for i in range(n):
            t = 2*math.pi*(i+.5)/n
            u,v = (math.copysign(abs(q)**power,q) for q in (math.cos(t),math.sin(t)))
            row.append(bm.verts.new((x+w*u*math.cos(a),y+d*v,z-w*u*math.sin(a))))
        if prev:
            for i in range(n):
                bm.faces.new((prev[i-1],prev[i],row[i],row[i-1]))
        else:
            bm.faces.new(row[::-1])
        prev = row
    bm.faces.new(prev)


def orb(key,x,y,z,w,d,h,n=8):
    loft(key,[(x,y,z+t*h,w*r,d*r,0) for t,r in
              [(-.98,.23),(-.6,.82),(0,1),(.6,.82),(.98,.23)]],n)


for s,p in [(-1,"Right"),(1,"Left")]:
    x = .48*s
    foot,leg = p+"Foot_",p+"LowerLeg_"
    box(foot+"Boot",(x,-.11,.235),(.84,1.05,.47),bevel=.08,taper=.94)
    box(leg+"Boot",(x,0,.704),(.77,.82,.65),taper=1.05)
    box(leg+"Hide",(x,0,.95),(.835,.88,.135))
    box(leg+"Snow",(x,0,1.105),(.87,.91,.23),bevel=.07)
    box(p+"UpperLeg_Cocoa",(x,0,1.60),(.785,.82,1.00),bevel=.085,taper=1.05)
    x = s*1.40
    arm,fore = p+"UpperArm_",p+"LowerArm_"
    box(arm+"Pine",(x,0,3.54 if s<0 else 3.426),(.83,.87,1.04 if s<0 else .812),bevel=.095,taper=1.07)
    box(arm+"Brass",(x,0,3.185),(.866,.91,.14))
    if s==1:
        box(arm+"Iron",(x,0,3.865),(1.02,1.065,.35),17,.08,.85)
        box(arm+"Steel",(x,0,3.97),(1.04,1.09,.38),17,.10,.73)
    x=s*1.46
    box(fore+"Pine",(x,0,2.94),(.74,.78,.38))
    box(fore+"Ruby",(x,0,2.57),(.72,.77,.62))
    for z in (2.31,2.83):
        box(fore+"Brass",(x,0,z),(.79,.84,.115))
    # Candy diagonals clipped at the gold cuff rings.
    for y in (-.387,.387):
        for dx in (-.154,.154):
            box(fore+"Snow",(x+dx,y,2.57),(.144,.026,.55),33,.005)
    hand = rig.build_hand(s,1.637*s,2.39,mats["Ruby"],col)
    hand.location.x += s*1.56 - (min(v.co.x for v in hand.data.vertices)+max(v.co.x for v in hand.data.vertices))/2 - hand.location.x
    hand.name=p+"Hand_Ruby"

box("LowerTorso_Pine",(0,0,2.18),(1.90,1.01,.54),taper=.89)
box("LowerTorso_Brass",(0,0,1.956),(1.91,1.025,.085))
box("UpperTorso_Pine",(0,0,3.19),(1.70,.98,1.54),bevel=.095,taper=1.12)
box("LowerTorso_Boot",(0,0,2.455),(1.84,1.085,.25))
box("LowerTorso_Brass",(0,-.56,2.455),(.49,.12,.34))
box("LowerTorso_Hide",(0,-.625,2.455),(.34,.04,.21))
box("LowerTorso_Brass",(.145,-.65,2.455),(.14,.046,.05))
box("UpperTorso_Hide",(0,-.54,3.21),(1.97,.092,.215),-32)
box("UpperTorso_Brass",(.05,-.602,3.24),(.34,.08,.34),-32)
box("UpperTorso_Hide",(.05,-.652,3.24),(.225,.04,.22),-32)
box("UpperTorso_Berry",(0,0,3.83),(1.91,1.24,.31),5,.115)
box("UpperTorso_Ruby",(0,0,3.98),(1.89,1.29,.26),-4,.1)
box("UpperTorso_Ruby",(.58,-.65,3.86),(.36,.31,.36),-17,.085)
box("UpperTorso_Ruby",(.69,-.64,3.52),(.25,.14,.55),-13)
box("UpperTorso_Berry",(.48,-.61,3.59),(.2,.13,.45),9)

loft("Head_Skin",[(0,0,z,w,d,0) for z,w,d in
     [(3.99,.55,.49),(4.09,.687,.59),(4.98,.687,.59),(5.10,.59,.51)]],16,.44)
for s in (-1,1):
    orb("Head_Ink",s*.26,-.578,4.57,.065,.032,.124)
    box("Head_Ink",(s*.265,-.587,4.706),(.245,.046,.055),-s*31,.012)
for x,z,a in [(-.156,4.298,23),(0,4.272,-3),(.16,4.325,-30)]:
    box("Head_Ink",(x,-.59,z),(.191,.036,.037),a,.007)
box("Head_Hair",(0,.30,4.69),(1.46,.72,.89),bevel=.16)
for s in (-1,1):
    box("Head_Hair",(s*.65,-.054,4.77),(.235,.78,.65),s*9,.07)
    loft("Head_Chestnut",[(s*.41,-.35,5.06,.296,.29,0),
         (s*.62,-.39,4.82,.18,.182,0),(s*.78,-.39,4.53,.014,.015,0)],8)
for i in range(3):
    x=.37-.24*i
    loft("Head_"+("Hair" if i==1 else "Chestnut"),
         [(x,-.53,5.105,.31,.218,30),(x-.18,-.608,4.988,.225,.184,42),
          (x-.46,-.659,4.855,.115,.116,54),(x-.70,-.606,4.747-.052*i,.018,.018,66)],8)
loft("Head_Snow",[(0,0,z,w,d,-6) for z,w,d in
     [(4.96,.786,.714),(5.02,.886,.801),(5.19,.887,.798),(5.26,.804,.723)]],16,.72)
loft("Head_Ruby",[(0,0,5.12,.826,.734,-6),(-.04,0,5.455,.748,.622,-14),
    (-.21,0,5.674,.546,.437,-38),(-.54,0,5.745,.333,.324,-87),
    (-.872,0,5.586,.226,.24,-133),(-1.035,-.07,5.25,.124,.132,-164),
    (-1.083,-.115,4.95,.062,.076,-175)],14)
orb("Head_Snow",-1.075,-.12,4.88,.235,.242,.243,12)

for key,bm in groups.items():
    rig.finalize_mesh(bm,key,mats[key.split("_")[-1]],col)
report=rig.export_and_qa(OUT/(NAME+".blend"),OUT/(NAME+".fbx"))
assert report["minZ"] == 0 and len({p["name"].split("_")[0] for p in report["parts"]})==15
(OUT/"colors.json").write_text(json.dumps(colors,indent=2)+"\n")
rig.setup_studio(640,760,(3,-14,6),(0,0,3))
scene=bpy.context.scene
scene.cycles.samples=8
scene.camera.data.type="ORTHO"
scene.world.node_tree.nodes.get("Background").inputs["Color"].default_value=(.34,.45,.65,1)
bpy.ops.mesh.primitive_plane_add(size=100,location=(0,0,-.008))
bpy.context.object.data.materials.append(rig.make_mat("Floor",(.41,.53,.76,1)))
for label,cam,target,scale in [
    ("Front",(3,-14,5),(0,0,3),6.9),("Back",(-4,14,5),(0,0,3),6.9),
    ("Side",(14,-1,4),(0,0,3),6.9),("Grip",(1,-4,1),(-1.48,0,2.4),1.94)]:
    scene.camera.location=cam
    scene.camera.rotation_euler=(Vector(target)-Vector(cam)).to_track_quat("-Z","Y").to_euler()
    scene.camera.data.ortho_scale=scale
    scene.render.filepath=str(OUT/(label+".png"))
    bpy.ops.render.render(write_still=True)

