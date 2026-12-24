# SPDX-License-Identifier: GPL-3.0-or-later
import bpy as b,math as m
from mathutils import Vector
b.ops.wm.read_factory_settings(use_empty=True)
s=b.context.scene
s.render.engine='CYCLES'
s.cycles.samples=96
s.cycles.use_denoising=False
s.render.film_transparent=True
s.render.resolution_x=320
s.render.resolution_y=480
s.render.resolution_percentage=100
s.world=b.data.worlds.new('studio')
s.world.color=(.33,.36,.42)
s.view_settings.view_transform='AgX'
s.view_settings.look='AgX - Medium High Contrast'
def point(o,v):
 o.rotation_euler=(Vector(v)-o.location).to_track_quat('-Z','Y').to_euler()
# 50 degrees above the board. The app puts a piece's foot 246/336 down its picture, which follows from this angle.
TILT=m.radians(50)
b.ops.object.camera_add(location=(0,-10.1*m.cos(TILT),.65+10.1*m.sin(TILT)))
cam=s.camera=b.context.object
cam.data.type='ORTHO'
cam.data.ortho_scale=1.8
point(cam,(0,0,.65))
def light(loc,power,size,color):
 b.ops.object.light_add(type='AREA',location=loc)
 o=b.context.object
 o.data.energy=power;o.data.size=size;o.data.color=color
 o.data.shape='RECTANGLE';o.data.size_y=size*2.7
 point(o,(0,0,.5))
light((-3,-3,4),340,1.6,(1,.89,.73))
light((3,-1,2),95,.65,(.78,.87,1))
light((0,3,3),400,2,(1,.84,.62))
light((-3,1,1),65,.45,(.75,.85,1))
mat=b.data.materials.new('lacquer')
mat.use_nodes=True
bs=mat.node_tree.nodes.get('Principled BSDF')
bs.inputs['Roughness'].default_value=.255
def finish(o):
 o.data.materials.append(mat)
 for f in o.data.polygons:f.use_smooth=True
 return o
def bevel(o,w):
 mod=o.modifiers.new('round','BEVEL');mod.width=w;mod.segments=3
 o.modifiers.new('normals','WEIGHTED_NORMAL')
 return finish(o)
def ball(x,y,z,a,c=None,d=None,r=0):
 b.ops.mesh.primitive_uv_sphere_add(segments=40,ring_count=24,location=(x,y,z))
 o=b.context.object;o.scale=(a,c or a,d or a);o.rotation_euler.y=r
 return finish(o)
def box(x,y,z,a,c,d,r=0,w=.009):
 b.ops.mesh.primitive_cube_add(size=1,location=(x,y,z))
 o=b.context.object;o.dimensions=(a,c,d)
 b.ops.object.transform_apply(location=False,rotation=False,scale=True)
 o.rotation_euler.z=r
 return bevel(o,w)
def lathe(profile):
 v=[];faces=[]
 for j,(z,r) in enumerate(profile):
  for i in range(96):
   t=i*m.pi/48;v.append((r*m.cos(t),r*m.sin(t),z))
   if j:
    k=j*96+i;h=j*96+(i+1)%96
    faces.append((k-96,h-96,h,k))
 mesh=b.data.meshes.new('turned')
 mesh.from_pydata(v,[],faces);o=b.data.objects.new('turned',mesh);s.collection.objects.link(o)
 return bevel(o,.004)
def cut(o,c):
 b.context.view_layer.objects.active=o
 mod=o.modifiers.new('slot','BOOLEAN');mod.object=c
 b.ops.object.modifier_apply(modifier=mod.name)
 b.data.objects.remove(c,do_unlink=True)
def piece(p):
 scale=dict(p=.79,k=1.05,q=1.02,b=.95,n=.96,r=.97)[p]
 base=[(0,0),(0,.32),(.015,.35),(.045,.365),(.07,.365),(.082,.35),(.09,.335),(.102,.335),(.115,.355),(.14,.354),(.17,.34),(.21,.30),(.24,.25),(.255,.225),(.265,.225),(.28,.25),(.30,.245),(.315,.21)]
 lathe([(z*scale,r*scale) for z,r in base])
 if p=='n':
  lathe([(.29,.23),(.32,.275),(.36,.27),(.4,.24),(.4,0)])
  horse=[ball(.064,0,.54,.204,.178,.245,-.35),ball(.106,0,.75,.147,.136,.275,-.18),ball(-.025,0,.931,.232,.14,.177,.42),ball(-.187,0,.84,.213,.105,.095,-.9),ball(-.292,0,.726,.081,.106,.08),ball(-.077,0,.85,.129,.146,.13)]
  for a in [-1,1]:horse.append(ball(.025,a*.08,1.074,.044,.038,.114,.27))
  for i in range(10):
   t=i/9;horse.append(ball(.10+.19*m.sin(t*1.5),0,1.022-.57*t,.066,.104,.11,-.72+.65*t))
  b.ops.object.select_all(action='DESELECT')
  for o in horse:o.select_set(True)
  o=horse[0];b.context.view_layer.objects.active=o
  b.ops.object.join();b.ops.object.transform_apply(location=False,rotation=True,scale=True)
  o.data.remesh_voxel_size=.009;b.ops.object.voxel_remesh()
  mod=o.modifiers.new('polish','SMOOTH');mod.iterations=6
  for a in [-1,1]:
   cut(o,ball(-.148,a*.133,.957,.047,.027,.032))
   ball(-.148,a*.116,.955,.018)
   cut(o,ball(-.314,a*.101,.748,.022))
  cut(o,box(-.34,0,.706,.115,.28,.012,w=.002))
  return
 h=dict(p=.54,b=.795,k=.92,q=.89,r=.672)[p]
 profile=[(.30*scale,.21*scale)]
 for i in range(21):
  t=i/20;profile.append((.31*scale+(h-.31*scale)*t,scale*((.19+.06*(1-t)**2+.015*t**6) if p=='r' else (.113+.098*(1-t)**3+.038*t**6))))
 profile.extend([(h+z,r*scale) for z,r in [(0,.176),(.014,.194),(.031,.19),(.04,.161),(.054,.235),(.074,.246),(.096,.228),(.106,.162),(.108,0)]])
 lathe(profile)
 if p=='p':ball(0,0,.771,.186)
 if p=='r':
  lathe([(.75,.215),(.80,.264),(.88,.264),(.88,.19),(.84,.19),(.84,0)])
  for i in range(8):
   a=i*m.pi/4;box(.222*m.cos(a),.222*m.sin(a),.916,.083,.115,.106,a)
 if p=='b':
  o=lathe([(.878,0),(.88,.119),(.925,.173),(.99,.19),(1.055,.174),(1.12,.13),(1.213,.031),(1.22,0)])
  c=box(-.102,0,1.147,.039,.56,.37);c.rotation_euler.y=-.62;cut(o,c)
  ball(0,0,1.228,.054)
 if p=='q':
  lathe([(.984,.143),(1.04,.135),(1.116,.16),(1.204,.215),(1.214,.213),(1.212,.156),(1.17,0)])
  ball(0,0,1.171,.163);ball(0,0,1.349,.055)
  for i in range(12):
   a=i*m.pi/6;ball(.205*m.cos(a),.205*m.sin(a),1.226,.033)
 if p=='k':
  lathe([(1.01,.151),(1.09,.15),(1.19,.193),(1.222,.195),(1.247,.17),(1.263,.097),(1.28,.082),(1.29,0)])
  box(0,0,1.397,.069,.078,.266);box(0,0,1.424,.217,.08,.07)
import os
for p in 'pnrbqk':
 piece(p)
 for color,rgb in [('w',(.84,.624,.375,1)),('b',(.019,.012,.01,1))]:
  bs.inputs['Base Color'].default_value=rgb
  s.render.filepath=os.path.abspath(color+p+'.png')
  b.ops.render.render(write_still=True)
 for o in list(s.objects):
  if o.type=='MESH':b.data.objects.remove(o,do_unlink=True)
