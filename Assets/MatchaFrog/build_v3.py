import bpy as B,os,math,numpy as np
from mathutils import Vector,Matrix
from math import pi,sin,cos
B.ops.wm.read_factory_settings(use_empty=True)
B.ops.import_scene.fbx(filepath=os.path.abspath('ClassicMannequin_With-Cages.fbx'))
cages={}
for o in list(B.data.objects):
 if o.name.endswith('_OuterCage') and o.name[0]!='_':
  vs=np.array([list(o.matrix_world@v.co) for v in o.data.vertices])
  cages[o.name.split('_')[0]]=(o,vs)
  if 'Right' not in o.name:print(o.name,vs.min(0).round(2),vs.max(0).round(2),len(o.data.uv_layers))
 else:B.data.objects.remove(o,do_unlink=True)
import json
S=B.context.scene
S.render.fps=30
S.unit_settings.system='METRIC'
S.unit_settings.scale_length=.01
S.render.engine='CYCLES'
S.cycles.samples=4
S.cycles.use_denoising=True
S.view_settings.view_transform='Standard'
S.render.resolution_x=720;S.render.resolution_y=760
S.render.resolution_percentage=100
S.world=B.data.worlds.new('Softbox');S.world.color=(.55,.55,.55)
S.render.film_transparent=True
arm=B.data.armatures.new('Frog')
rig=B.data.objects.new('Armature',arm);S.collection.objects.link(rig)
B.context.view_layer.objects.active=rig
B.ops.object.mode_set(mode='EDIT')
bones={}
def bone(n,p,par=None):
 b=arm.edit_bones.new(n);b.head=p;b.tail=Vector(p)+Vector((0,.12,0))
 if par:b.parent=arm.edit_bones[par]
 bones[n]=(p,par)
bone('Root',(0,0,1))
bone('HumanoidRootNode',(0,0,1),'Root')
bone('LowerTorso',(0,0,1),'HumanoidRootNode')
bone('UpperTorso',(0,0,1.19),'LowerTorso')
bone('Head',(0,0,1.91),'UpperTorso')
bone('DynamicHead',(0,0,2.55),'Head')
for t,d in [('Left',1),('Right',-1)]:
 for l,x,z,par in [('UpperArm',.66,1.68,'UpperTorso'),('LowerArm',.92,1.39,t+'UpperArm'),('Hand',1.08,1.11,t+'LowerArm'),('UpperLeg',.42,.99,'LowerTorso'),('LowerLeg',.445,.61,t+'UpperLeg'),('Foot',.46,.27,t+'LowerLeg')]:bone(t+l,(x*d,0,z),par)
 for l,x,y,z in [('Lid',.77,-.48,3.64),('EyeTop',.77,-.6,3.9),('EyeBottom',.77,-.6,3.33),('Eye',.77,-.48,3.64),('Brow',.55,-.46,3.85),('Cheek',.96,-.69,2.63),('Corner',.55,-.94,2.71),('Lip',.22,-1,2.55)]:bone(t+l,(d*x,y,z),'DynamicHead')
bone('UpperLip',(0,-1,2.59),'DynamicHead');bone('Jaw',(0,-1,2.52),'DynamicHead')
B.ops.object.mode_set(mode='OBJECT')
green='B5D653';light='FFF2AA';ink='302029';pink='FF8972'
def rgb(c):return (np.array([int(c[i:i+2],16) for i in (0,2,4)])/255)**2.2
def sp(a,e):return np.sign(a)*abs(a)**e
def bind(o,n):
 o.parent=rig
 m=o.modifiers.new('Skin','ARMATURE');m.object=rig
 for i,w in enumerate(n):
  for g,k in w.items():
   if k>0:(o.vertex_groups.get(g) or o.vertex_groups.new(name=g)).add([i],float(k),'REPLACE')
def start(n):
 global N,V,F,U,W,tex,slot
 N=n;V=[];F=[];U=[];W=[];slot=0
 tex=np.zeros((1024,1024,4),dtype=np.float32);tex[:,:,:3]=rgb(green);tex[:,:,3]=1
def oval(center,r,color=green,res=(16,9),e=.83,tilt=0,kind='',joint=None):
 global slot
 nx,nz=res
 j=slot;slot+=1
 if not j:box=(0,0,1024,640)
 else:box=((j-1)%5*200,640+(j-1)//5*96,200,96)
 x0,y0,ww,hh=box
 def pos(u,v):
  a=(u-.5)*2*pi;b=(v-.5)*pi
  x=sp(np.sin(a),e)*sp(np.cos(b),e);y=-sp(np.cos(a),e)*sp(np.cos(b),e);z=sp(np.sin(b),e)
  if kind=='face':x=x*(1-.105*z)
  X=x*r[0];Y=y*r[1];Z=z*r[2]
  if kind=='lid':Z=Z+.048*x*x;Y=Y+.049*x*x
  if kind=='smile':Z=Z+.177*x*x;Y=Y+.075*x*x
  if kind=='body':
   Z=(-.036+.518*(z+1)) if N=='UpperTorso' else (-1+.539*(z+1))
   h=Z;f=max(0,1-abs(h)**2.2)**.46 if np.isscalar(h) else np.maximum(0,1-abs(h)**2.2)**.46; X=sp(np.sin(a),e)*.738*f;Y=-sp(np.cos(a),e)*.61*f;Z=1.19+np.where(h>0,.8*h,.37*h)-center[2]
  if kind=='body' and np.isscalar(v) and (N=='UpperTorso' and v==0 or N=='LowerTorso' and v==1):Z=1.19-center[2]
  if kind=='body' and np.isscalar(v) and v in (0,1):X=Y=0
  return X*cos(tilt)+Z*sin(tilt)+center[0],Y+center[1],Z*cos(tilt)-X*sin(tilt)+center[2]
 def uv(i,k):return ((x0+6+(ww-12)*i/nx)/1024,(y0+6+(hh-12)*k/nz)/1024)
 v,u=np.mgrid[:hh,:ww];x,y,z=pos((u-5.5)/(ww-12),(v-5.5)/(hh-12))
 canvas=tex[y0:y0+hh,x0:x0+ww,:3];canvas[:]=rgb(color)
 def paint(mask,c):canvas[mask]=rgb(c)
 if kind=='face':
  paint((y<0)&((x/1.245)**2+((z-2.34)/.575)**2<1),light)
  for d in [-1,1]:
   paint((y<0)&(((x-d*.94)/.198)**2+((z-2.66)/.156)**2<1),pink)
   paint((y<0)&(((x-d*.108)/.034)**2+((z-2.955)/.043)**2<1),'53622A')
  for a,b,r0,c in [(-.72,3.11,.13,'91B644'),(-.42,3.25,.085,'9CBD44'),(.64,2.87,.16,'92B344'),(.86,3.04,.075,'99BE47')]:
   paint((y>0)&(((x-a)*.84)**2+(z-b)**2<r0*r0),c)
 if kind=='body':
  paint((y<0)&((x/.49)**2+((z-1.4)/.51)**2<1),light)
  for a,b,r0 in [(-.28,1.47,.108),(.05,1.59,.075),(.28,1.35,.14)]:paint((y>0)&((x-a)**2+(z-b)**2<r0*r0),'91B13E')
 if kind=='foot':paint((y<-.32)&(z<.25-(x-center[0])**2*.98),light)
 if kind=='pupil':
  paint((y<center[1])&((x-center[0]-.098)**2+(z-center[2]-.137)**2<.062**2),'FFFFFF')
 base=len(V)
 def idx(i,k):return base if k==0 else base+1+(nz-1)*nx if k==nz else base+1+(k-1)*nx+i%nx
 for k in range(nz+1):
  for i in range(nx if 0<k<nz else 1):
   x,y,z=pos(i/nx,k/nz);V.append((x,y,z));w={joint or N:1}
   t='Left' if x>0 else 'Right'
   if kind=='smile':
    a=min(1,(abs(x)/.58)**2);q=k/nz
    w={t+'Corner':a,'UpperLip':q*(1-a),'Jaw':.5*(1-q)*(1-a),t+'Lip':.5*(1-q)*(1-a)}
   if kind=='face':
    a=.52*math.exp(-((abs(x)-.9)**2+(z-2.66)**2+(y+.72)**2)*6);w={t+'Cheek':a,N:1-a}
   if kind=='socket':
    a=.7*max(0,(z-3.64)/.45);w={t+'Brow':a,N:1-a}
   if joint and joint.endswith('Eye'):
    h=(z-3.615)/.405
    w={joint+'Top':max(h,0),joint+'Bottom':max(-h,0),joint:1-abs(h)}
   if kind=='face' and y<-.52 and abs(x)<.94 and 2.02<z<3.04:
    z0=2.53+.175*(min(1,abs(x)/.58)**2)
    wt=.86*max(0,1-abs(z-z0)/.49)*min(1,(.94-abs(x))/.31)
    corner=min(1,(abs(x)/.50)**2)
    w={N:1-wt,t+'Corner':wt*corner,('UpperLip' if z>z0 else 'Jaw'):wt*(1-corner)}
   W.append(w)
 for k in range(nz):
  for i in range(nx):
   p=[(i,k),(i+1,k),(i+1,k+1),(i,k+1)]
   for tri in [(0,1,2),(0,2,3)]:
    f=[idx(*p[h]) for h in tri]
    if len(set(f))==3:F.append(f);U.extend([uv(*p[h]) for h in tri])
geo={}
def finish():
 mesh=B.data.meshes.new(N+'_Geo');mesh.from_pydata(V,[],F);mesh.update()
 o=B.data.objects.new(mesh.name,mesh);S.collection.objects.link(o);geo[N]=o
 uv=mesh.uv_layers.new();uv.data.foreach_set('uv',np.array(U,dtype='f').ravel())
 for p in mesh.polygons:p.use_smooth=True
 bind(o,W)
 mat=B.data.materials.new(N);mat.use_nodes=True
 img=B.data.images.new(N,1024,1024,alpha=False,float_buffer=True)
 img.pixels.foreach_set(tex.ravel());img.filepath_raw=os.path.abspath('Textures/'+N+'.png');img.file_format='PNG';img.save()
 path=img.filepath_raw;B.data.images.remove(img);img=B.data.images.load(path);img.pack()
 node=mat.node_tree.nodes.new('ShaderNodeTexImage');node.image=img
 mat.node_tree.links.new(node.outputs[0],mat.node_tree.nodes.get('Principled BSDF').inputs[0]);mesh.materials.append(mat)
 print(N,len(F))
os.makedirs('Textures',exist_ok=True)
start('Head')
oval((0,0,2.747),(1.365,.984,.86),res=(40,19),e=.76,kind='face')
for d,t in [(1,'Left'),(-1,'Right')]:
 oval((d*.77,-.215,3.592),(.488,.526,.508),res=(18,10),e=.98,kind='socket')
 oval((d*.77,-.574,3.615),(.395,.24,.394),'FFF8CB',(18,10),.99,joint=t+'Eye')
 oval((d*.74,-.705,3.622),(.295,.151,.31),'261C22',(18,10),.99,kind='pupil',joint=t+'Eye')
 oval((d*.77,-.565,3.595),(.234,.027,.022),ink,(12,5),.95,kind='lid',joint=t+'Lid')
oval((0,-.997,2.524),(.578,.038,.032),ink,(24,7),.92,kind='smile')
finish()
start('UpperTorso');oval((0,0,1.545),(.73,.605,.497),res=(24,16),kind='body');finish()
start('LowerTorso');oval((0,0,1.1),(.684,.567,.265),res=(24,14),kind='body');finish()
for d,t in [(1,'Left'),(-1,'Right')]:
 for l,x,y,z,rx,ry,rz,tilt in [('UpperArm',.839,0,1.535,.238,.272,.306,-.72),('LowerArm',1.012,0,1.24,.239,.26,.258,-.46),('Hand',1.105,-.043,.982,.252,.286,.245,-.24),('UpperLeg',.417,0,.81,.357,.394,.302,-.07),('LowerLeg',.446,0,.45,.379,.406,.297,-.045),('Foot',.457,-.074,.23,.411,.497,.23,0)]:
  start(t+l);oval((x*d,y,z),(rx,ry,rz),tilt=d*tilt,kind='foot' if l=='Foot' else '')
  if l=='Hand':oval((.95*d,-.195,1.005),(.111,.126,.14),res=(10,6))
  finish()

def render(name,angle):
 cam=B.data.objects.new('Lens',B.data.cameras.new('Lens'));S.collection.objects.link(cam)
 cam.location=(10*sin(angle),-10*cos(angle),2.55);cam.rotation_euler=(Vector((0,0,2.05))-cam.location).to_track_quat('-Z','Y').to_euler()
 cam.data.type='ORTHO';cam.data.ortho_scale=4.66;S.camera=cam
 S.render.filepath=os.path.abspath(name+'.png');B.ops.render.render(write_still=True)
 B.data.objects.remove(cam,do_unlink=True)
for i,(p,power) in enumerate([((-4,-5,7),370),((4,-4,4),180),((1,3,6),410)]):
 l=B.data.lights.new('Soft','AREA');l.energy=power;l.shape='DISK';l.size=5
 o=B.data.objects.new('Soft',l);S.collection.objects.link(o);o.location=p;o.rotation_euler=(Vector((0,0,2))-o.location).to_track_quat('-Z','Y').to_euler()
for o,v in cages.values():o.hide_render=True



head=geo['Head'];head['RootFaceJoint']='DynamicHead'
poses={'Neutral':{},'EyesLookDown':{},'JawDrop':{'Jaw':(0,-.08,-.38)},'Pucker':{},'ChinRaiser':{'Jaw':(0,-.04,.045),'UpperLip':(0,-.04,.06)},'ChinRaiserUpperLip':{'UpperLip':(0,-.05,.105)}}
for t,d in [('Left',1),('Right',-1)]:
 eye=t+'Eye';lip=t+'Lip';corner=t+'Corner'
 poses['EyesLookDown'][eye]=(0,.005,-.082)
 poses['JawDrop'][lip]=(0,-.05,-.18)
 poses['Pucker'][corner]=(-d*.28,-.14,-.08)
 poses['Pucker'][lip]=(-d*.11,-.18,-.06)
 poses[t+'EyeClosed']={t+'Lid':(0,-.19,0),eye:(0,.341,0),eye+'Top':(0,.34,-.389),eye+'Bottom':(0,.34,.389),t+'Brow':(0,0,-.06)}
 poses[t+'LipCornerPuller']={corner:(d*.075,-.02,.19)}
 poses[t+'CheekRaiser']={t+'Cheek':(0,-.058,.108)}
 poses[t+'InnerBrowRaiser']={t+'Brow':(-d*.05,0,.128)}
 poses[t+'LipCornerDown']={corner:(0,-.055,-.39)}
 poses[t+'LowerLipDepressor']={lip:(0,-.04,-.21)}
poses['Pucker']['UpperLip']=(0,-.155,.05)
S.frame_start=0;S.frame_end=len(poses)-1
for i,(nm,moves) in enumerate(poses.items()):
 head['Frame'+str(i)]=nm;S.timeline_markers.new(nm,frame=i)
 for n in bones:
  if bones[n][1]=='DynamicHead':
   p=rig.pose.bones[n];p.location=moves.get(n,(0,0,0));p.keyframe_insert(data_path='location',frame=i)
S.frame_set(0)
# Fit reference cage surfaces with shared seam points.
from mathutils.bvhtree import BVHTree
points={};bounds={}
hm=geo['Head'].data
tree=BVHTree.FromPolygons([v.co for v in hm.vertices],[p.vertices[:] for p in hm.polygons])
def surface(q):
 origin=Vector((0,0,2.81))
 d=(Vector(q)-origin).normalized()
 hit=tree.ray_cast(origin+d*3,-d)[0]
 return np.array(hit+d*.04) if hit else q

for n,(o,vs) in cages.items():
 o.matrix_world=Matrix.Identity(4)
 cloud=np.array([list(v.co) for v in geo[n].data.vertices])
 mid=(cloud.max(0)+cloud.min(0))/2;rad=np.ptp(cloud,0)/2
 bounds[n]=[mid.tolist(),rad.tolist()]
 norm=(vs-(vs.max(0)+vs.min(0))/2)/(np.ptp(vs,0)/2)
 for v,a,w in zip(o.data.vertices,vs,norm):
  q=w/max(np.sum(abs(w)**2.6)**(1/2.6),.01)
  dest=mid+q*(rad+.065)
  if n=='Head':
   dest=surface(dest)
   if a[1]<-.355:
    ax=abs(a[0])
    newx=np.interp(ax,[0,.15,.25,.38,.5],[0,.48,.76,1.069,1.24])
    newz=np.interp(a[2],[1.45,1.60,1.655,1.675,1.695,1.85,2.02,2.10,2.18,2.32,2.65],[1.98,2.27,2.416,2.53,2.645,2.99,3.345,3.622,3.89,4.02,4.08])
    if a[2]<1.8:
     newx=np.interp(ax,[0,.08,.15,.31,.5],[0,.26,.526,.94,1.19])
     newz+=.145*min(1,(ax/.15)**2)
    xx=np.sign(a[0])*newx
    hit=tree.ray_cast(Vector((xx,-2,newz)),Vector((0,1,0)))[0]
    if hit:
     blend=min(1,max(0,(-a[1]-.355)/.061))
     dest=dest*(1-blend)+blend*np.array([xx,hit.y-.03,newz])
  if n.endswith('Hand'):
   dest=mid+w*(rad+.045)
  points.setdefault(tuple(a.round(6)),[]).append((v,dest))
 bind(o,[{n:1}]*len(vs))
 o.display_type='WIRE';o.hide_set(True)
for group in points.values():
 dest=np.mean([p for v,p in group],0)
 for v,p in group:v.co=dest
# Keep cage topology and UVs intact while opening up tiny slivers.
owners={v.as_pointer():g for g in points.values() for v,p in g}
for iteration in range(12):
 changes=0
 for n,(o,vs) in cages.items():
  for tri in o.data.loop_triangles:
   verts=[o.data.vertices[i] for i in tri.vertices]
   a,b,c=sorted(verts,key=lambda v:(v.co-sum((u.co for u in verts),Vector())/3).length)
   edge=(c.co-b.co).normalized()
   altitude=(a.co-b.co)-edge*(a.co-b.co).dot(edge)
   if altitude.length<.006:
    delta=altitude.normalized()*(.008-altitude.length) if altitude.length>1e-6 else edge.orthogonal().normalized()*.008
    for v,p in owners[a.as_pointer()]:v.co+=delta
    changes+=1
 if not changes:break
print('slivers',changes)
att=[]
def attach(n,par,pos):
 ob=B.data.objects.new(n+'_Att',None);S.collection.objects.link(ob)
 ob.empty_display_type='ARROWS';ob.empty_display_size=.085;ob.location=pos
 ob.parent=rig;ob.parent_type='BONE';ob.parent_bone=par
 ob.location=Vector(pos)-arm.bones[par].tail_local
 ob.rotation_euler=(pi/2,0,0) if 'Grip' not in n else (0,0,0)
 att.append(ob)
for n,p in [('Hat',(0,0,3.6)),('Hair',(0,-.29,3.57)),('FaceFront',(0,-.98,2.9)),('FaceCenter',(0,-.83,2.92))]:attach(n,'Head',p)
for n,p in [('Neck',(0,0,1.91)),('BodyFront',(0,-.58,1.46)),('BodyBack',(0,.58,1.46))]:attach(n,'UpperTorso',p)
for n,y in [('Front',-.57),('Center',0),('Back',.57)]:attach('Waist'+n,'LowerTorso',(0,y,1.05))
for t,d in [('Left',1),('Right',-1)]:
 attach(t+'Collar','UpperTorso',(.52*d,0,1.76));attach(t+'Shoulder',t+'UpperArm',(.8*d,0,1.746))
 attach(t+'Grip',t+'Hand',(1.11*d,0,.96));attach(t+'Foot',t+'Foot',(.46*d,0,.02))
S.frame_set(0)
for ob in B.context.selected_objects:ob.select_set(False)
for ob in [rig,*geo.values(),*att,*[o for o,v in cages.values()]]:
 ob.hide_set(False);ob.select_set(True)
B.context.view_layer.objects.active=rig
B.ops.export_scene.fbx(filepath=os.path.abspath('MatchaFrog_v3.fbx'),use_selection=True,add_leaf_bones=False,use_custom_props=True,apply_unit_scale=True,bake_anim_use_all_actions=False,bake_anim_use_nla_strips=False,bake_anim_simplify_factor=0,path_mode='COPY',embed_textures=True)
for ob in B.context.selected_objects:ob.select_set(False)
for o,v in cages.values():o.hide_set(True)
for ob in att:ob.hide_set(True)
rig.hide_set(True)
B.context.preferences.filepaths.save_version=0
B.ops.wm.save_as_mainfile(filepath=os.path.abspath('MatchaFrog_v3.blend'))
render('Front',0);render('Side',pi/2);render('Back',pi)
S.frame_set(2);render('Jaw',0);S.frame_set(6);render('Blink',0);S.frame_set(0)
data={'bones':bones,'poses':poses,'parts':{}}
for n,o in geo.items():
 m=o.data
 data['parts'][n]=dict(v=[[round(x,5) for x in v.co] for v in m.vertices],f=[list(p.vertices) for p in m.polygons],uv=[[round(x,5) for x in u.uv] for u in m.uv_layers.active.data],weights=[{o.vertex_groups[g.group].name:round(g.weight,4) for g in v.groups} for v in m.vertices])
json.dump(data,open('preview.json','w'),separators=(',',':'))
