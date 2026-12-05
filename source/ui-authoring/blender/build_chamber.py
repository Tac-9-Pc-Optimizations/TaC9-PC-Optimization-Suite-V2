"""Blender-authored, moving TaC9 chassis and routed energy for the full-screen test intro."""
import bpy
import math
import os
import random
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, 'assets')
random.seed(91)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)

def material(name, color, metal=0, rough=.4, emission=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = (*color, 1)
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Roughness'].default_value = rough
    shader.inputs['Emission Color'].default_value = (*color, 1)
    shader.inputs['Emission Strength'].default_value = emission
    return mat

graphite = material('Ceramic graphite chassis', (.032,.041,.050), .65, .38)
dark = material('Deep machined recess', (.009,.014,.02), .35, .48)
edge = material('Brushed titanium edges', (.23,.28,.33), .85, .3)
blue_metal = material('Blue anodized inlay', (.013,.16,.29), .78, .3)
gold_metal = material('Satin gold inlay', (.42,.28,.07), .78, .35)
blue = material('Routed blue conductor', (.025,.32,1), .15, .25, 4)
gold = material('Routed gold conductor', (1,.55,.025), .15, .25, 4)

def bevel(obj, amount):
    mod = obj.modifiers.new('Precision bevel', 'BEVEL')
    mod.width = amount
    mod.segments = 3
    obj.modifiers.new('Weighted machined normals', 'WEIGHTED_NORMAL')

def panel(name, polygon, depth, front, mat, parent, amount=.055):
    n = len(polygon)
    verts = [(x,y,z) for y in (front, front + depth) for x,z in polygon]
    faces = [tuple(reversed(range(n))),tuple(range(n,n*2))]
    faces += [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    obj.parent = parent
    bevel(obj, amount)
    return obj

def bar(name, a, b, width, mat, parent, depth=.07):
    dx,dz = b[0]-a[0],b[1]-a[1]
    length = math.hypot(dx,dz)
    nx,nz = -dz/length*width/2,dx/length*width/2
    return panel(name,[(a[0]+nx,a[1]+nz),(b[0]+nx,b[1]+nz),(b[0]-nx,b[1]-nz),(a[0]-nx,a[1]-nz)],depth,-.26,mat,parent,min(.025,width*.2))

def tube(name, paths, width, mat, parent, **extras):
    curve = bpy.data.curves.new(name,'CURVE')
    curve.dimensions = '3D'
    curve.bevel_depth = width
    curve.bevel_resolution = 2
    for points in paths:
        spline = curve.splines.new('POLY')
        spline.points.add(len(points)-1)
        for i,(p,co) in enumerate(zip(spline.points, points)):
            p.co = (*co,1)
            if extras.get('tac9BurstTier'):
                p.radius = max(.035, (1-i/(len(points)-1))**.65)
    obj = bpy.data.objects.new(name,curve)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    obj.parent = parent
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target='MESH')
    for key,value in extras.items(): obj[key] = value
    return obj

parts = []
for q,(sx,sz) in enumerate(((1,1),(-1,1),(-1,-1),(1,-1))):
    part = bpy.data.objects.new('TaC9 retracting quadrant %d'%q,None)
    bpy.context.collection.objects.link(part)
    part['tac9Chassis'] = True
    part['tac9SideX'],part['tac9SideY'] = sx,sz
    parts.append(part)
    def poly(points): return [(x*sx,z*sz) for x,z in points]
    panel('Layered structural carrier',poly([(1.65,2.7),(2.7,1.65),(12,1.65),(13,7.5),(1.65,7.5)]),.7,.42,dark,part)
    panel('Chamfered monolithic face',poly([(1.94,3.1),(3.1,1.94),(11.7,1.94),(12.4,7.3),(1.94,7.3)]),.32,.02,graphite,part)
    panel('Inner titanium shoulder',poly([(1.75,2.8),(2.8,1.75),(3.18,1.75),(1.75,3.18)]),.32,-.1,edge,part,.025)
    inset = blue_metal if q%2==0 else gold_metal
    for i in range(3):
        start,end = (3.35+i*.22,2.24),(7.5+i*.22,6.38)
        bar('Diagonal milled spine',tuple(v*s for v,s in zip(start,(sx,sz))),tuple(v*s for v,s in zip(end,(sx,sz))),.09,inset,part)
    for i in range(16):
        x=5.2+i*.34
        a,b = (x*sx,2.55*sz),((x+1.9)*sx,4.45*sz)
        bar('Heat exchanger fin',a,b,.14,dark,part,.13)
        bar('Fin machined lip',(a[0]+sx*.065,a[1]),(b[0]+sx*.065,b[1]),.018,edge,part,.04)
    for x,z in ((3.5,2.45),(3.0,5.7),(10.4,5.3)):
        bpy.ops.mesh.primitive_cylinder_add(vertices=12,radius=.13,depth=.09,location=(x*sx,-.24,z*sz),rotation=(math.pi/2,0,0))
        obj=bpy.context.object
        obj.name='Recessed titanium fastener'
        obj.parent=part
        obj.data.materials.append(edge)
        bevel(obj,.015)
        bar('Fastener slot',((x-.065)*sx,z*sz),((x+.065)*sx,z*sz),.026,dark,part,.015)
    paths=[]
    for lane in range(3):
        offset=lane*.15
        coords=[(11.5,6.25+offset),(7.65,6.25+offset),(3.75-offset,2.36),(2.58-offset,2.36),(1.84,1.62+offset)]
        paths.append([(sx*x,-.37,sz*z) for x,z in coords])
    tube('Etched conductor beds',paths,.055,dark,part)
    tube('TaC9 light channels',paths,.022,blue if q%2==0 else gold,part,tac9Channel=True,tac9ChannelColor='blue' if q%2==0 else 'gold',tac9ChannelPhase=q*.7)

# Branching conductors discharge from the emblem, not arbitrary screen corners.
burst = bpy.data.objects.new('TaC9 emblem discharge',None)
bpy.context.collection.objects.link(burst)
burst['tac9Discharge'] = True
for k in range(7):
    angle=k*math.tau/7+random.uniform(-.20,.20)
    lateral=[0.0]*129
    stride,amplitude=128,.8
    while stride>1:
        half=stride//2
        for j in range(0,128,stride): lateral[j+half]=(lateral[j]+lateral[j+stride])*.5+random.uniform(-amplitude,amplitude)
        stride=half;amplitude*=.53
    points=[]
    reach=random.uniform(8,14)
    for i in range(129):
        t=i/128
        radial=2.12+t*reach
        jitter=lateral[i]
        points.append((math.cos(angle)*radial-math.sin(angle)*jitter,-1.9+math.sin(t*5+k)*.2,math.sin(angle)*radial+math.cos(angle)*jitter))
    paths=[points]
    for j in (21,38,64,87):
        base=Vector(points[j])
        fork=angle+random.uniform(.18,.62)*(1 if j%2 else -1)
        branch=[]
        for i in range(19):
            t=i/18
            branch.append(tuple(base+Vector((math.cos(fork)*t*2.3,0,math.sin(fork)*t*2.3+random.uniform(-.065,.065)))))
        paths.append(branch)
    for tier,w in (('core',.014),('halo',.060)):
        tube('Blender discharge %s %d'%(tier,k),paths,w,blue if k%2 else gold,burst,tac9BurstTier=tier,tac9ChannelColor='blue' if k%2 else 'gold',tac9ChannelPhase=k*.63)

# Batch static chassis geometry per quadrant; keep conductors separately addressable.
for part in parts:
    meshes=[o for o in part.children if o.type=='MESH' and not o.get('tac9Channel')]
    bpy.ops.object.select_all(action='DESELECT')
    for obj in meshes:
        obj.select_set(True)
        bpy.context.view_layer.objects.active=obj
        for mod in list(obj.modifiers): bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.context.view_layer.objects.active=meshes[0]
    bpy.ops.object.join()
    bpy.context.object.name=part.name+' machined assembly'

bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(filepath=os.path.join(ASSETS,'tac9-chamber.glb'),export_format='GLB',use_selection=True,export_apply=True,export_extras=True,export_cameras=False,export_lights=False)

# The editable Blender scene includes the actual globe as an assembled reference.
burst.hide_render=True
burst.hide_viewport=True
for obj in burst.children: obj.hide_render=True
source=os.path.join(ROOT,'blender','splash-poster.blend')
with bpy.data.libraries.load(source,link=False) as (data_from,data_to):
    data_to.objects=[n for n in data_from.objects if n not in ('Floor','Camera') and not any(s in n for s in ('softbox','rim','edge','fill'))]
for obj in data_to.objects:
    if obj: bpy.context.collection.objects.link(obj)
scene=bpy.context.scene
scene.render.engine='CYCLES'
scene.cycles.samples=64
scene.cycles.use_denoising=True
try:
    prefs=bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type='OPTIX'
    prefs.get_devices()
    for d in prefs.devices: d.use=d.type=='OPTIX'
    scene.cycles.device='GPU'
except Exception: pass
scene.world.use_nodes=True
scene.world.node_tree.nodes['Background'].inputs[0].default_value=(.018,.028,.04,1)
scene.world.node_tree.nodes['Background'].inputs[1].default_value=.6
for name,pos,power,color,size in [('Ceiling softbox',(0,-6,6),1700,(.68,.8,1),9),('Blue channel fill',(-6,-4,1),1300,(.035,.3,1),5),('Gold channel fill',(6,-4,-1),1000,(1,.6,.1),4)]:
    data=bpy.data.lights.new(name,'AREA');data.energy=power;data.color=color;data.shape='DISK';data.size=size
    obj=bpy.data.objects.new(name,data);bpy.context.collection.objects.link(obj);obj.location=pos
    obj.rotation_euler=(Vector((0,0,0))-obj.location).to_track_quat('-Z','Y').to_euler()
bpy.ops.object.camera_add(location=(0,-16,1.5))
cam=bpy.context.object;cam.rotation_euler=(Vector((0,0,0))-cam.location).to_track_quat('-Z','Y').to_euler();cam.data.lens=42;scene.camera=cam
scene.render.resolution_x=1920;scene.render.resolution_y=1080;scene.render.resolution_percentage=100
scene.view_settings.view_transform='AgX'
scene.render.image_settings.file_format='PNG'
scene.render.filepath=os.path.join(ASSETS,'chamber-poster.png')
scene.frame_set(1)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT,'blender','tac9-chamber.blend'))
bpy.ops.render.render(write_still=True)
print('BLENDER CHAMBER COMPLETE',flush=True)
