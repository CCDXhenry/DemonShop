"""Build the A05 articulated courier in Blender background mode. Coordinates in studs, facing -Z."""
import bpy, bmesh, json, math
from mathutils import Vector, Matrix
from math import sin,cos,pi
from pathlib import Path
out=Path(__file__).resolve().parents[2]/"Assets/Models/A05"
out.mkdir(exist_ok=True,parents=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
colors=dict(ink="101122",frame="292743",plate="514F78",steel="8991AE",shell="DBE7F3",
            glass="080E22",cyan="12EED4",pink="FF00BF",white="B4FFFF",violet="763AC2")
groups={}
joints={}
def joint(name,parent,*pos):
    global group
    group=name
    joints[name]=[parent,pos]
def vec(v):return Vector((v[0],-v[2],v[1]))
def add(col,loc,verts,faces,bev=0,rot=None):
    bm=groups.setdefault((group,col),bmesh.new())
    points=[bm.verts.new(vec(Vector(loc)+(rot@Vector(v) if rot else Vector(v)))) for v in verts]
    fs=[bm.faces.new([points[j] for j in f]) for f in faces]
    bmesh.ops.recalc_face_normals(bm,faces=fs)
    if bev:
        bmesh.ops.bevel(bm,geom=list({e for f in fs for e in f.edges}),offset=bev,segments=1,affect="EDGES",clamp_overlap=True)
def R(axis,a):return Matrix.Rotation(a,3,axis)
def prism(c,p,poly,d,b=.012,r=None):
    n=len(poly)
    add(c,p,[(x,y,z) for z in (-d/2,d/2) for x,y in poly],
        [list(range(n)),list(range(n,n*2))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)],b,r)
def box(c,x,y,z,w,h,d,k=0,b=.012,r=None):
    u,v=w/2,h/2
    poly=[(-u+k,-v),(u-k,-v),(u,-v+k),(u,v-k),(u-k,v),(-u+k,v),(-u,v-k),(-u,-v+k)] if k else [(-u,-v),(u,-v),(u,v),(-u,v)]
    prism(c,(x,y,z),poly,d,min(b,w*.22,h*.22,d*.22),r)
def disc(c,x,y,z,a,d,axis="Y",n=12,b=0):
    prism(c,(x,y,z),[(a*cos(i*2*pi/n),a*sin(i*2*pi/n)) for i in range(n)],d,b,
          {"X":R("Y",pi/2),"Y":R("X",pi/2),"Z":None}[axis])
def rod(c,start,end,a,n=8):
    u,v=Vector(start),Vector(end)
    prism(c,(u+v)/2,[(a*cos(i*2*pi/n),a*sin(i*2*pi/n)) for i in range(n)],(v-u).length,0,Vector((0,0,1)).rotation_difference(v-u).to_matrix())
joint("Hull","Root",0,1.65,0)
box("frame",0,1.63,0,1.53,1.84,1.06,.29,.08)
box("ink",0,1.12,-.13,1.32,.84,1.02,.22,.06)
for i in range(3):
    box("plate",0,.87+i*.195,-.61,.86+i*.105,.145,.15,.052)
    box("cyan" if i==1 else "ink",0,.87+i*.195,-.693,.46,.044,.024,b=0)
box("plate",0,2.04,0,1.96,.97,1.22,.24,.064)
box("ink",0,2,-.536,1.85,.96,.39,.22,.045)
prism("shell",(0,2.06,-.715),[(-.89,.24),(-.63,.43),(.63,.43),(.89,.24),(.56,-.31),(.32,-.43),(-.32,-.43),(-.56,-.31)],.24,.045)
box("frame",0,2.07,-.843,1.02,.46,.06,.105)
box("pink",0,1.737,-.84,.38,.047,.023,b=0)
# Raised serial in a seven-segment typeface
for j,segments in enumerate(["abcefg","g","abcdef","acdfg"]):
    for i,key in enumerate("abcdefg"):
        if key not in segments:continue
        x,y=[(0,1),(1,.5),(1,-.5),(0,-1),(-1,-.5),(-1,.5),(0,0)][i]
        box("white",(1.5-j)*.205-x*.067,2.07+y*.134,-.881,.033 if x else .131,.118 if x else .03,.022,b=0)
for s in [-1,1]:
    box("pink",s*.669,2.149,-.842,.068,.326,.025,r=R("Z",-s*.53))
    rod("steel",(s*.45,.77,-.42),(s*.83,1.81,-.43),.079)
    rod("frame",(s*.45,.77,-.42),(s*.64,1.29,-.43),.124)
    box("violet",s*.791,1.59,-.06,.18,.68,.94,.08)
    for i in range(3):box("ink",s*.89,1.42+i*.155,0,.03,.078,.62,b=0)
joint("Pan","Hull",0,2.51,0)
for y,a,d,c in [(2.54,.44,.12,"ink"),(2.61,.37,.063,"pink"),(2.68,.335,.1,"steel")]:disc(c,0,y,0,a,d)
joint("Head","Pan",0,2.69,0)
box("shell",0,3.223,0,1.91,1.15,1.29,.247,.093)
box("plate",0,3.209,-.436,1.962,1.075,.65,.236,.055)
box("ink",0,3.191,-.68,1.87,.974,.31,.225,.047)
box("glass",0,3.196,-.807,1.748,.854,.137,.197,.052)
box("shell",0,3.708,-.53,1.41,.176,.6,.05,.016)
box("frame",0,3.793,.04,.76,.76,.025,.08,b=0,r=R("X",pi/2))
for i in range(5):box("steel",0,3.805,-.2+i*.116,.52,.019,.049,b=0)
box("frame",0,3.23,.62,1.48,.68,.106,.14)
for i in range(4):box("ink",0,3.075+i*.105,.68,.86,.059,.025,b=0)
for s in [-1,1]:
    group='Head'
    box("pink",s*.605,3.21,.68,.072,.28,.029)
    for i in range(2):box("pink",s*(.59+.083*i),3.049,-.878,.044,.092,.022,b=0,r=R("Z",-.32))
    for x,a,d,c in [(.949,.368,.175,"frame"),(1.05,.293,.084,"steel"),(1.103,.227,.044,"ink")]:disc(c,s*x,3.218,-.037,a,d,"X",16,.008)
    if s<0:
        for i in range(3):box("cyan" if i==1 else "plate",-1.128,3.11+i*.107,-.04,.036,.055,.294,b=0)
        rod("frame",(-1.022,3.37,.055),(-1.095,3.743,.236),.052)
        disc("pink",-1.095,3.745,.236,.058,.087)
    joint("Eye"+("R" if s>0 else "L"),"Head",s*.378,3.211,-.89)
    box("cyan",s*.378,3.211,-.889,.192,.394,.045,.084,.009)
    box("white",s*.378,3.304,-.915,.109,.122,.015,.035,b=0)
joint("Scanner","Head",1.06,3.21,-.1)
for z,a,d,c in [(-.46,.213,.67,"frame"),(-.695,.225,.119,"violet"),(-.818,.189,.102,"steel"),(-.88,.151,.047,"ink"),(-.913,.113,.033,"pink"),(-.936,.056,.027,"white")]:disc(c,1.042,3.238,z,a,d,"Z",16,.006)
for s,side in [(-1,"L"),(1,"R")]:
    x=1.28*s
    joint("Shoulder"+side,"Hull",x,2.18,0)
    for u,a,d,c in [(1.165,.429,.51,"frame"),(1.39,.421,.203,"shell"),(1.502,.328,.063,"ink"),(1.537,.266,.032,"cyan"),(1.568,.216,.052,"plate"),(1.6,.117,.031,"ink")]:
        disc(c,s*u,2.18,0,a,d,"X",16,.008)
    box("pink",x,2.17,-.424,.256,.093,.026,b=0)
    E=(s*1.414,1.18,.14)
    rod("ink",(x,2.18,0),E,.194)
    rod("steel",(x,1.96,-.215),(E[0],1.24,-.06),.069)
    box("shell",s*1.48,1.615,.074,.284,.57,.52,.085,.04,R("Z",s*.135))
    for i in range(2):box("plate",s*1.5,1.49+i*.115,-.186,.175,.054,.034,b=0)
    joint("Elbow"+side,"Shoulder"+side,*E)
    x=E[0]
    for dx,a,d,c in [(0,.289,.53,"plate"),(.26,.217,.093,"ink"),(.316,.143,.04,"pink"),(.344,.081,.035,"steel")]:
        disc(c,x+s*dx,1.18,.14,a,d,"X")
    box("frame",x,1.18,-.245,.549,.51,.775,.119,.032)
    box("violet",x,1.412,-.236,.437,.131,.638,.041)
    for u in [-1,1]:box("steel",x+u*.211,1.306,-.372,.078,.09,.718,b=.01)
    box("cyan",x,1.48,-.238,.088,.021,.38,b=0)
    joint("Slide"+side,"Elbow"+side,x,1.18,-.59)
    for u in [-1,1]:rod("steel",(x+u*.119,1.18,.08),(x+u*.119,1.18,-1.033),.083)
    box("ink",x,1.18,-.884,.402,.318,.598,.067)
    box("shell",x,1.18,-.76,.489,.398,.201,.098)
    joint("Wrist"+side,"Slide"+side,x,1.18,-1.08)
    for y,a,d,c in [(1.17,.186,.308,"steel"),(1.042,.305,.135,"ink"),(.958,.283,.061,"pink"),(.884,.331,.13,"plate"),(.808,.183,.047,"cyan")]:
        disc(c,x,y,-1.08,a,d,"Y",12,.005)
    for i in range(3):
        t=2*pi*i/3
        def at(a,y):return (x+a*sin(t),y,-1.08+a*cos(t))
        key=side+str(i+1)
        joint("Digit"+key,"Wrist"+side,*at(.267,.888))
        rod("shell",at(.267,.888),at(.418,.593),.104,6)
        box("frame",*at(.405,.62),.181,.17,.174,.036,.009,R("Y",t))
        joint("Tip"+key,"Digit"+key,*at(.418,.593))
        rod("plate",at(.418,.593),at(.31,.327),.081,6)
        box("cyan",*at(.289,.351),.136,.095,.084,b=.01,r=R("Y",t))
    joint("Vector"+side,"Hull",s*.464,.794,0)
    for y,a,d,c in [(.712,.393,.307,"frame"),(.552,.376,.124,"pink"),(.39,.421,.272,"plate"),(.26,.455,.117,"steel"),(.156,.415,.159,"ink"),(.068,.335,.085,"cyan"),(.031,.235,.062,"white")]:
        disc(c,s*.464,y,0,a,d,"Y",12,.01)
    for i in range(8):
        t=i*pi/4
        box("frame",s*.464+.406*sin(t),.396,.406*cos(t),.125,.213,.064,b=.006,r=R("Y",t))
    joint("Trim"+side,"Hull",s*.856,.995,.22)
    for y,a,d,c in [(.934,.17,.371,"steel"),(.746,.181,.122,"frame"),(.659,.12,.07,"pink")]:disc(c,s*.856,y,.22,a,d)
joint("Rack","Hull",0,1.648,.53)
box("frame",0,1.648,.62,2.209,1.714,.221,.111,.038)
for s in [-1,1]:
    box("steel",s*1.074,1.65,.826,.096,1.455,.386,.032)
    box("pink",s*1.074,1.65,1.025,.049,.837,.027,b=0)
for i in range(6):
    x=(i%3-1)*.68
    y=1.27+.76*(i//3)
    group="Rack"
    box("ink",x,y,.744,.63,.706,.055,.069)
    disc("plate",x,y-.187,.966,.212,.062)
    box("steel",x,y-.24,.91,.506,.062,.426,.023)
    box("ink",x,y-.249,1.125,.384,.103,.056,.036)
    joint("Latch"+str(i+1),"Rack",x,y+.234,.771)
    box("violet",x,y+.228,.934,.295,.085,.419,.028)
    box("steel",x,y+.19,1.139,.24,.094,.075,.028)
    box("cyan",x,y+.19,1.182,.126,.052,.022,b=0)
mats={}
for c,h in colors.items():
    mat=mats[c]=bpy.data.materials.new(c)
    mat.diffuse_color=tuple((k/255)**2.2 for k in bytes.fromhex(h))+(1,)
    mat.metallic=.28
    mat.roughness=.34
parts={}
for (g,c),bm in groups.items():
    name=g+"_"+c
    bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=.0002)
    bmesh.ops.triangulate(bm,faces=list(bm.faces))
    mesh=bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    ob=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(ob)
    mesh.materials.append(mats[c])
    lo,hi=[Vector([fn(v.co[i] for v in mesh.vertices) for i in range(3)]) for fn in (min,max)]
    p=(lo+hi)*.5
    mesh.transform(Matrix.Translation(-p))
    ob.location=p
    parts[name]=[[round(v,5) for v in (p.x,p.z,-p.y,*[abs(i) for i in (hi.x-lo.x,hi.z-lo.z,hi.y-lo.y)])],len(mesh.polygons)]
    bm.free()
sc=bpy.context.scene
sc.unit_settings.scale_length=.28
bpy.ops.wm.save_as_mainfile(filepath=str(out/"A05.blend"))
bpy.ops.export_scene.fbx(filepath=str(out/"A05.fbx"),apply_scale_options="FBX_SCALE_ALL",mesh_smooth_type="FACE",add_leaf_bones=False)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.fbx(filepath=str(out/"A05.fbx"))
assert set(o.name for o in sc.objects)==set(parts)
bounds={}
for o in sc.objects:
    bm=bmesh.new()
    bm.from_mesh(o.data)
    assert all(e.is_manifold for e in bm.edges),o.name
    assert all(math.isfinite(a) for v in bm.verts for a in v.co)
    assert len(bm.faces)==parts[o.name][1]<20000
    assert all(f.calc_area()>1e-10 for f in bm.faces),o.name
    vs=[o.matrix_world@v.co for v in bm.verts]
    bounds[o.name]=[(min(v[i] for v in vs),max(v[i] for v in vs)) for i in range(3)]
    bm.free()
for n,B in bounds.items():
    for key in ("Wrist","Elbow","Slide","Shoulder","Vector","Trim","Digit","Tip","Eye"):
        if n.startswith(key+"L"):
            suffix=n[len(key)+1:]
            if suffix[0] in "23":suffix=str(5-int(suffix[0]))+suffix[1:]
            D=bounds[key+"R"+suffix]
            assert abs(B[0][0]+D[0][1])<.0001 and abs(B[0][1]+D[0][0])<.0001,(n,B,D)
def linked(a,b):
    return all(max(u[0],v[0])<=min(u[1],v[1])+.012 for u,v in zip(a,b))
seen={"Hull_frame"}
while True:
    extra={n for n,B in bounds.items() if n not in seen and any(linked(B,bounds[k]) for k in seen)}
    if not extra:break
    seen.update(extra)
assert len(seen)==len(bounds),set(bounds)-seen
print("QA",len(parts),sum(p[1] for p in parts.values()),[(min(b[i][0] for b in bounds.values()),max(b[i][1] for b in bounds.values())) for i in range(3)])
(out/"rig.json").write_text(json.dumps(dict(colors=colors,joints=joints,parts=parts),indent=1))
sc.render.engine="CYCLES"
sc.cycles.samples=4
sc.render.resolution_x=sc.render.resolution_y=510
sc.render.resolution_percentage=100
sc.world=bpy.data.worlds.new("Studio")
sc.world.color=(.48,.52,.63)
sc.view_settings.view_transform="Standard"
for ob in sc.objects:
    mat=ob.data.materials[0]
    mat.diffuse_color=mats[ob.name.split("_")[-1]].diffuse_color
    mat.use_nodes=True
    mat.diffuse_color=tuple((k/255)**2.2 for k in bytes.fromhex(colors[ob.name.split('_')[-1]]))+(1,)
    shader=mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value=mat.diffuse_color
    if ob.name.split("_")[-1] in ["cyan","white","pink"]:
        shader.inputs["Emission Color"].default_value=mat.diffuse_color
        shader.inputs["Emission Strength"].default_value=.95
target=Vector((0,0,1.89))
for pos,power in [((-4,5,7),230),((3,-3,5),165),((4,4,2),65)]:
    bpy.ops.object.light_add(type="AREA",location=pos)
    l=bpy.context.object
    l.data.energy=power
    l.data.shape="DISK"
    l.data.size=4
    l.rotation_euler=(target-l.location).to_track_quat("-Z","Y").to_euler()
bpy.ops.object.camera_add()
cam=sc.camera=bpy.context.object
cam.data.lens=47
for i,pos in enumerate([(4,7,2),(-5,-7,1),(8,0,0),(0,.001,7)]):
    cam.location=target+Vector(pos)
    cam.rotation_euler=(target-cam.location).to_track_quat("-Z","Y").to_euler()
    sc.render.filepath=str(out/f"view{i}.png")
    bpy.ops.render.render(write_still=True)

