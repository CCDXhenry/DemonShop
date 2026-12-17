"""Run with blender -b Assets/Models/A05/A05.blend -P Tools/Gameplay/check_a05.py."""
import bpy, math, json
from mathutils import Vector as V, Matrix as M
from mathutils.bvhtree import BVHTree
from pathlib import Path
out=Path(bpy.data.filepath).parent
joints=json.loads((out/"rig.json").read_text())["joints"]
points={g:V(v) for g,(_,v) in joints.items()}
groups={}
for o in bpy.context.scene.objects:
    g=o.name.split("_")[0]
    vs,fs=groups.setdefault(g,([],[]))
    off=len(vs)
    for v in o.data.vertices:
        x,z,y=o.matrix_world@v.co
        if o.name in ("SlideL_steel","SlideR_steel"):
            z=-.08+(z+.08)*1.331/1.113
        vs.append(V((x,y,-z)))
    fs.extend([[off+i for i in f.vertices] for f in o.data.polygons])
def tree(g,m):
    vs,fs=groups[g]
    return BVHTree.FromPolygons([m@v for v in vs],fs,all_triangles=True)
def place(p,t,r):return M.Translation(t)@r.to_4x4()@M.Translation(-p)
def pivot(p,r):return place(p,p,r)
def rot(axis,a):return M.Rotation(a,3,axis)
def reach(side,goal,elbow,stroke,opening):
    a,b,w=[points[g+side] for g in ("Shoulder","Elbow","Wrist")]
    u=(b-a).length
    v=(w-b).length+stroke
    d=(goal-a).length
    assert abs(u-v)<d<u+v
    n=(goal-a).normalized()
    h=(u*u-v*v+d*d)/(2*d)
    e=a+n*h+(elbow-n*elbow.dot(n)).normalized()*math.sqrt(u*u-h*h)
    r=(w-b).rotation_difference(goal-e).to_matrix()
    ms={"Shoulder"+side:place(a,a,(b-a).rotation_difference(e-a).to_matrix()),
        "Elbow"+side:place(b,e,r),"Slide"+side:place(w,goal,r),"Wrist"+side:place(w,goal,rot("Y",math.pi/2 if goal.y>2.5 else math.pi/3))}
    for i in range(3):
        k=side+str(i+1)
        t=2*math.pi*i/3
        def turn(a):return rot("Y",t)@rot("X",math.radians(a))@rot("Y",-t)
        ms["Digit"+k]=ms["Wrist"+side]@pivot(points["Digit"+k],turn(-opening))
        ms["Tip"+k]=ms["Digit"+k]@pivot(points["Tip"+k],turn(9))
    return ms
def check(name,poses,balls):
    trees={g:tree(g,poses.get(g,M.Identity(4))) for g in groups}
    for g,t in trees.items():
        for k,b in trees.items():
            if k<=g or (k not in poses and g not in poses) or joints[g][0]==k or joints[k][0]==g:continue
            assert not t.overlap(b),("CONTACT",name,g,k)
    for i,(center,radius) in enumerate(balls):
        assert all((center-other).length>radius+r for other,r in balls[:i])
        d=sorted((round(t.find_nearest(center)[3]-radius,5),g) for g,t in trees.items())
        assert d[0][0]>0,(name,d[:5])
        print("CLEAR",name,d[:5])
    return {g:[round(x,7) for x in [*m.translation,*[v for row in m.to_3x3() for v in row]]] for g,m in poses.items()}
check("Load",{},[(V((x,y,.966)),.156) for x in (-.68,0,.68) for y in (1.27175,2.03175)])
result={}
for name in ("Top","Cross"):
    poses={}
    balls=[]
    for s,side in [(-1,"L"),(1,"R")]:
        if name=="Top":
            goal=V((s*2.25,2.18,-2.8))
            elbow=V((s,0,0))
            stroke=.76
        else:
            goal=V((-s*.15,2.04+s*.81,-1.96-s*.34))
            elbow=V((s,.89,-1))
            stroke=.77 if s>0 else .48
        poses.update(reach(side,goal,elbow,stroke,34))
        balls.append((goal+V((0,-.92749,0)),.52))
    result[name]=check(name,poses,balls)
(out/"poses.json").write_text(json.dumps(result))

