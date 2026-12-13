"""Pose a textured, skinned reindeer and render the TaC9 sleigh's flight plates in Blender Cycles."""
import argparse
import json
import math
import sys
from pathlib import Path
import bpy
from mathutils import Matrix, Quaternion, Vector
from bpy_extras.object_utils import world_to_camera_view

project = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument('--output', type=Path, required=True)
parser.add_argument('--shot', choices=['out','back','away'], default='out')
parser.add_argument('--frames', help='Comma-separated proof frames; omit to render the full shot')
parser.add_argument('--deer-proof', action='store_true')
parser.add_argument('--rudolph-proof', action='store_true')
parser.add_argument('--width', type=int, default=1440)
parser.add_argument('--samples', type=int, default=12)
args = parser.parse_args(sys.argv[sys.argv.index('--')+1:])
args.output = args.output.resolve()
args.output.mkdir(exist_ok=True, parents=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
prefs = bpy.context.preferences.addons['cycles'].preferences
for backend in ('OPTIX','CUDA','HIP','ONEAPI','METAL'):
    try:
        prefs.compute_device_type=backend
        prefs.refresh_devices()
        devices=[d for d in prefs.devices if d.type==backend]
        if devices:
            for d in prefs.devices: d.use = d in devices
            scene.cycles.device='GPU'
            break
    except (TypeError,RuntimeError): pass
scene.cycles.samples=args.samples
scene.cycles.use_denoising=True
scene.cycles.denoising_use_gpu=scene.cycles.device=='GPU'
scene.cycles.max_bounces=4
scene.render.fps=30
scene.render.resolution_x=args.width
scene.render.resolution_y=int(round(args.width*0.413/2)*2)
scene.render.resolution_percentage=100
scene.render.image_settings.file_format='PNG'
scene.render.image_settings.color_mode='RGBA'
scene.render.image_settings.compression=12
scene.render.film_transparent=True
scene.render.use_persistent_data=True
scene.view_settings.view_transform='AgX'
scene.view_settings.look='AgX - Medium High Contrast'
scene.view_settings.exposure=-.72
scene.world=bpy.data.worlds.new('Cold clear December evening')
scene.world.use_nodes=True
scene.world.node_tree.nodes['Background'].inputs[0].default_value=(.45,.54,.72,1)
scene.world.node_tree.nodes['Background'].inputs[1].default_value=.42

def empty(name,location=(0,0,0),parent=None):
    ob=bpy.data.objects.new(name,None);scene.collection.objects.link(ob)
    ob.parent=parent;ob.location=location
    return ob

def lamp(name,at,target,color,energy,size):
    data=bpy.data.lights.new(name,'AREA')
    data.energy=energy;data.color=color;data.shape='DISK';data.size=size
    ob=bpy.data.objects.new(name,data);scene.collection.objects.link(ob);ob.location=at
    ob.rotation_euler=(Vector(target)-ob.location).to_track_quat('-Z','Y').to_euler()

lamp('Gold lodge windows',(2,-5,7),(2,0,1),(1,.77,.53),1450,7)
lamp('Cool softbox',(4,4,6),(2,0,1),(.55,.73,1),1750,7)
lamp('Sleigh rim',(-3,2,3),(-.5,0,.8),(1,.46,.22),650,3)
lamp('Face and antler highlights',(8,-2.7,4),(2,0,1.2),(1,.88,.72),950,4)
lamp('Return side warm fill',(1,7,4),(2,0,1),(1,.8,.61),1250,6)

lamp('Lead warm key',(12,-4.5,6.5),(8.6,0,1.5),(1,.82,.66),840,5.0)
lamp('Lead moonlight',(9.3,4.8,6.3),(8.6,0,1.6),(.64,.81,1),720,5.5)
def smooth(lo,hi,t):
    v=max(0,min(1,(t-lo)/(hi-lo)))
    return v*v*(3-2*v)

def gait(keys,phase):
    q=(phase%1)*len(keys); i=math.floor(q); frac=q-i
    # Periodic Catmull-Rom keeps the hoof moving through the contact and suspension poses.
    a,b,c,d=(keys[k%len(keys)] for k in (i-1,i,i+1,i+2))
    return .5*((2*b)+(-a+c)*frac+(2*a-5*b+4*c-d)*frac**2+(-a+3*b-3*c+d)*frac**3)

def skin_template():
    bpy.ops.import_scene.gltf(filepath=str(project/'src/christmas-studio/flight-source/christmas-reindeer.glb'))
    body=next(o for o in bpy.context.selected_objects if o.type=='MESH')
    bpy.context.view_layer.update()
    base=body.matrix_world.copy()
    coords=[]
    for v in body.data.vertices:
        original=base@v.co
        coords.append(Vector((-original.y,original.x,original.z)))
    floor=min(v.z for v in coords)
    for i,v in enumerate(body.data.vertices):
        coords[i].z-=floor
        v.co=coords[i]
    body.parent=None
    body.matrix_world.identity()
    body.name='Reindeer fur, antlers and bell harness'
    bpy.context.view_layer.update()
    for face in body.data.polygons: face.use_smooth=True
    base_arm=bpy.data.armatures.new('Reindeer shoulder, hock, hoof and neck skeleton')
    rig=bpy.data.objects.new('Reindeer gallop skeleton',base_arm);scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active=rig;rig.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    def bone(name,head,tail,parent=None):
        b=base_arm.edit_bones.new(name);b.head=head;b.tail=tail
        if parent: b.parent=base_arm.edit_bones[parent]
    bone('chest',(-.26,0,.82),(.19,0,.89))
    bone('neck',(.18,0,.88),(.34,0,1.21),'chest')
    bone('head',(.35,0,1.19),(.62,0,1.24),'neck')
    bone('tail',(-.49,0,.91),(-.65,0,1.08),'chest')
    knots={}
    for front in (True,False):
        for near in (True,False):
            side=-1 if near else 1; prefix=('fore' if front else 'hind')+('L' if near else 'R')
            xyz=([(.16,.125,.80),(.075,.13,.54),(.125,.12,.345),(.14,.115,.113),(.215,.115,.025)] if front else
                 [(-.41,.14,.79),(-.39,.145,.55),(-.545,.13,.365),(-.525,.135,.119),(-.45,.135,.021)])
            xyz=[(x,y*side,z) for x,y,z in xyz]
            for k in range(4):
                bone(prefix+str(k),xyz[k],xyz[k+1],prefix+str(k-1) if k else 'chest')
            knots[prefix]=xyz
    bpy.ops.object.mode_set(mode='OBJECT')
    body.parent=rig
    modifier=body.modifiers.new('Deform textured reindeer skin','ARMATURE');modifier.object=rig;modifier.use_deform_preserve_volume=True
    groups={b.name:body.vertex_groups.new(name=b.name) for b in base_arm.bones}
    for i,(x,y,z) in enumerate(coords):
        head=smooth(1.13,1.31,z)*smooth(-.06,.23,x)
        if z>1.43: head=1
        neck=smooth(.80,1.13,z)*smooth(.01,.19,x)*(1-head)
        tail=smooth(.55,.65,-x)*smooth(.86,.97,z)*(1-head-neck)
        front=x>-.18;near=y<0; prefix=('fore' if front else 'hind')+('L' if near else 'R')
        fulcrum=.15 if front else -.43
        limb=(1-smooth(.53,.84,z))*max(0,1-smooth(.13,.31,abs(x-fulcrum))*smooth(.47,.6,z))
        limb*=1-head-neck-tail
        leg=knots[prefix]
        hip=smooth(leg[1][2]-.058,leg[1][2]+.065,z)
        knee=smooth(leg[2][2]-.047,leg[2][2]+.052,z)*(1-hip)
        cannon=smooth(leg[3][2]-.035,leg[3][2]+.038,z)*(1-hip-knee)
        weights={'head':head,'neck':neck,'tail':tail,'chest':max(0,1-head-neck-tail-limb),
                 prefix+'0':hip*limb,prefix+'1':knee*limb,prefix+'2':cannon*limb,prefix+'3':max(0,1-hip-knee-cannon)*limb}
        for name,weight in weights.items():
            if weight>.00005: groups[name].add([i],weight,'REPLACE')
    return rig,body

rig0,body0=skin_template()
def rotation(pose,name,angle,axis=(0,1,0)):
    b=pose.bones[name]
    rest=b.bone.matrix_local.to_quaternion()
    b.rotation_quaternion=rest.inverted()@Quaternion(Vector(axis),math.radians(angle))@rest

def deer_action():
    # Global pitch targets (degrees) for shoulder/stifle, knee, hock/cannon and hoof, head-facing +X.
    front=((-50,-52,-26,8,28,21,-5,-33),(-44,-37,-18,21,63,78,49,-8),
           (-51,-32,-7,26,88,122,92,28),(-43,-29,0,27,83,102,82,21))
    hind=((24,38,22,-11,-45,-57,-31,4),(45,40,20,-12,-21,1,28,56),
          (40,34,14,-36,-55,-31,-1,37),(34,42,22,-27,-46,-35,-7,24))
    for f in range(1,122):
        phase=(f-1)/30
        rotation(rig0.pose,'neck',-14+5*math.sin(2*math.pi*(phase-.09)))
        rotation(rig0.pose,'head',5+5*math.sin(2*math.pi*(phase-.22)))
        rotation(rig0.pose,'tail',6*math.sin(2*math.pi*phase))
        for name in ('neck','head','tail'):rig0.pose.bones[name].keyframe_insert('rotation_quaternion',frame=f)
        for isfront,keys in ((True,front),(False,hind)):
            for near,delay in ((True,0),(False,.14)):
                prefix=('fore' if isfront else 'hind')+('L' if near else 'R');previous=0
                for k in range(4):
                    angle=gait(keys[k],phase+delay+(0 if isfront else .12))
                    rotation(rig0.pose,prefix+str(k),angle-previous)
                    rig0.pose.bones[prefix+str(k)].keyframe_insert('rotation_quaternion',frame=f)
                    previous=angle
deer_action()

if not args.deer_proof:
    sys.path.insert(0,str(project/'tools'))
    from christmas_sleigh_rider import build_rider
    sled,nearhand,farhand=build_rider()
else:
    sled=empty('Test driver')
    nearhand=empty('Near hand',(.3,-.25,1.2),sled);farhand=empty('Far hand',(.3,.25,1.2),sled)
for f in range(1,122):
    t=(f-1)/30*math.tau
    sled.location.z=.06*math.sin(t*.5)
    sled.rotation_euler.y=math.radians(1.7*math.sin(t*.5+.5))
    sled.rotation_euler.x=math.radians(1.2*math.cos(t*.25))
    sled.keyframe_insert('location',frame=f);sled.keyframe_insert('rotation_euler',frame=f)

formation=[]
for row in range(4):
    x=2.05+1.74*row; spread=.83+.075*math.sin(row*math.pi/3); z=.16+.16*row
    formation.extend([(x,-spread,z,1.09-.012*row,(3,17,8,23)[row],30),
                      (x+.34,spread,z+.31,1.06+.01*row,(16,2,21,10)[row],30)])
formation.append((9.55,.05,1.05,.96,5,24))
gallop=rig0.animation_data.action
bridles=[];tugs=[];bodies=[]
def to_bone(ob,rig,bone_name,rest_position):
    # Blender places a bone-parented child at the posed bone's tail.
    bone=rig.data.bones[bone_name]
    rest_tail=bone.matrix_local @ Matrix.Translation((0,bone.length,0))
    ob.parent=rig;ob.parent_type='BONE';ob.parent_bone=bone_name
    ob.matrix_basis=rest_tail.inverted() @ Matrix.Translation(rest_position)

def lead_nose(rig,body):
    # Locate the front of the textured muzzle before evaluating the gallop.
    candidates=[v.co.copy() for v in body.data.vertices if 1.03<v.co.z<1.40 and abs(v.co.y)<.112]
    foremost=max(v.x for v in candidates)
    muzzle=[v for v in candidates if v.x>foremost-.012]
    tip=Vector((foremost-.012,0,sum(v.z for v in muzzle)/len(muzzle)))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=28,ring_count=16,radius=1)
    red=bpy.context.object;red.name='Rudolph ruby nose'
    red.data.transform(Matrix.Diagonal(Vector((.083,.085,.077,1))))
    for face in red.data.polygons:face.use_smooth=True
    mat=bpy.data.materials.new('Polished ruby with luminous core');mat.use_nodes=True
    surface=mat.node_tree.nodes.get('Principled BSDF')
    surface.inputs['Base Color'].default_value=(.58,.002,.004,1)
    surface.inputs['Roughness'].default_value=.21
    surface.inputs['Emission Color'].default_value=(1,.008,.003,1)
    # A bright facing core falls to garnet at the edge. The glossy coat still
    # catches the lodge highlights; a small red practical lights the actual fur.
    surface.inputs['Coat Weight'].default_value=.36
    facing=mat.node_tree.nodes.new('ShaderNodeFresnel')
    facing.inputs['IOR'].default_value=1.48
    ramp=mat.node_tree.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].position=.015
    ramp.color_ramp.elements[0].color=(.92,.017,.004,1)
    ramp.color_ramp.elements[1].position=.70
    ramp.color_ramp.elements[1].color=(.095,.0008,.002,1)
    mat.node_tree.links.new(facing.outputs[0],ramp.inputs[0])
    mat.node_tree.links.new(ramp.outputs['Color'],surface.inputs['Emission Color'])
    surface.inputs['Emission Strength'].default_value=1.52
    red.data.materials.append(mat);to_bone(red,rig,'head',tip)
    glow=bpy.data.lights.new('Ruby reflection on the muzzle','POINT')
    glow.energy=1.45;glow.color=(1,.025,.009);glow.shadow_soft_size=.082
    gl=bpy.data.objects.new('Rudolph muzzle light',glow);scene.collection.objects.link(gl)
    gl.parent=red;gl.location=(-.02,-.084,.032)
    return red

for i,(x,y,z,scale,offset,period) in enumerate(formation):
    lead=i==len(formation)-1
    if i==0:rig,body=rig0,body0
    else:
        rig=rig0.copy();rig.data=rig0.data;scene.collection.objects.link(rig)
        body=body0.copy();body.data=body0.data.copy() if lead else body0.data
        scene.collection.objects.link(body);body.parent=rig
        body.modifiers['Deform textured reindeer skin'].object=rig
    if lead:
        # Shorter antlers and a lighter build distinguish the lead in silhouette.
        for vert in body.data.vertices:
            v=vert.co
            if v.z>1.45:
                v.z=1.45+(v.z-1.45)*.72
                v.y*=1-.14*smooth(1.45,1.69,v.z)
        nose=lead_nose(rig,body)
    bodies.append(body)
    body.name='Rudolph' if lead else 'Reindeer pair '+str(i//2+1)+(' left' if i%2==0 else ' right')
    rig.animation_data_clear();rig.animation_data_create()
    strip=rig.animation_data.nla_tracks.new().strips.new('Independent flying gallop',1-offset,gallop)
    strip.scale=period/30;strip.repeat=5
    mount=empty('Lead mount' if lead else 'Team deer '+str(i+1))
    rig.parent=mount;mount.scale=(scale,scale*(.94 if lead else 1),scale)
    for f in range(1,122):
        t=(f-1+offset)*math.tau/period
        mount.location=(x+.074*math.cos(t),y+.029*math.sin(t),z+(.184 if lead else .13+.005*(i%4))*math.sin(t-.4))
        mount.rotation_euler=(.018*math.cos(t),(.084 if lead else .070)*math.sin(t+.62)-(.055 if lead else 0),.024*math.sin(t-.3))
        mount.keyframe_insert('location',frame=f);mount.keyframe_insert('rotation_euler',frame=f)
    harness_sides=(-1,1) if lead else ((-1,) if i%2==0 else (1,))
    for side in harness_sides:
        rein=empty('Leather bridle eye');to_bone(rein,rig,'neck',(.31,side*.116,1.078))
        tug=empty('Breastcollar tug');to_bone(tug,rig,'chest',(.02,side*.165,.88))
        bridles.append(rein);tugs.append(tug)


# Flexible swept-leather reins and the two pulling traces follow each moving attachment.
def strap(name,colour,radius):
    curve=bpy.data.curves.new(name,'CURVE');curve.dimensions='3D'
    curve.resolution_u=8;curve.bevel_depth=radius;curve.bevel_resolution=2
    spline=curve.splines.new('NURBS');spline.points.add(4);spline.order_u=3;spline.use_endpoint_u=True
    ob=bpy.data.objects.new(name,curve);scene.collection.objects.link(ob)
    mat=bpy.data.materials.new(name);mat.diffuse_color=colour;mat.use_nodes=True
    bs=mat.node_tree.nodes.get('Principled BSDF');bs.inputs['Base Color'].default_value=colour
    bs.inputs['Roughness'].default_value=.34;curve.materials.append(mat)
    return spline

links=[]
for side in range(2):
    line=nearhand if side==0 else farhand
    pull=empty('Running hitch',(.82,-.44 if side==0 else .44,.42),sled)
    for index in range(side,len(bridles),2):
        links.append((line,bridles[index],strap('Leather driving line',(.16,.053,.018,1),.011),.09))
        links.append((pull,tugs[index],strap('Crimson pulling trace',(.35,.035,.019,1),.014),.06))
        line,pull=bridles[index],tugs[index]


def set_reins(f):
    for a,b,sp,sag in links:
        a=a.matrix_world.translation;b=b.matrix_world.translation
        for j,pnt in enumerate(sp.points):
            u=j/4
            point=a.lerp(b,u)
            point.z-=4*u*(1-u)*(sag+.016*math.sin((f-1)*math.tau/30))
            pnt.co=(*point,1)

camdata=bpy.data.cameras.new('Holiday flight camera')
cam=bpy.data.objects.new('Holiday flight camera',camdata);scene.collection.objects.link(cam);scene.camera=cam
camdata.lens=54
scene.frame_start=1
scene.frame_end=90 if args.shot=='back' else 120
# Use the same motion envelope at every pose so the camera does not pulse with the hooves.
scene.frame_set(1);bpy.context.view_layer.update()
def corners(lo,hi):
    return [Vector((x,y,z)) for x in (lo[0],hi[0]) for y in (lo[1],hi[1]) for z in (lo[2],hi[2])]
envelope=[]
if not args.deer_proof:
    pts=[o.matrix_world@Vector(v) for o in sled.children_recursive if o.type in ('MESH','CURVE','FONT') for v in o.bound_box]
    if pts:
        envelope+=corners([min(v[j] for v in pts)-.13 for j in range(3)],[max(v[j] for v in pts)+.13 for j in range(3)])
for x,y,z,k,_,_ in formation:
    envelope+=corners((x-.87*k,y-.43*k,z-.36*k),(x+.87*k,y+.43*k,z+2.23*k))
def position_camera(f):
    t=(f-1)/(scene.frame_end-1)
    if args.shot=='out':yaw=-66+5*math.sin(t*math.tau);elevation=13+3*math.cos(t*math.tau)
    elif args.shot=='back':yaw=65+89*smooth(.24,1,t);elevation=17+9*smooth(.38,.98,t)
    else:yaw=154+3*math.sin(t*math.tau);elevation=26+2*math.sin(t*math.tau)
    if args.rudolph_proof:yaw=-48;elevation=12
    a,e=map(math.radians,(yaw,elevation))
    view=Vector((math.cos(a)*math.cos(e),math.sin(a)*math.cos(e),math.sin(e)))
    q=(-view).to_track_quat('-Z','Y');horizontal=q@Vector((1,0,0));vertical=q@Vector((0,1,0))
    fit=envelope if not args.rudolph_proof else [bodies[-1].matrix_world@Vector(v) for v in bodies[-1].evaluated_get(bpy.context.evaluated_depsgraph_get()).bound_box]
    focus=sum(fit,Vector())/len(fit)
    aspect=scene.render.resolution_x/scene.render.resolution_y
    tan_x=camdata.sensor_width/(2*camdata.lens);tan_y=tan_x/aspect
    for _ in range(4):
        pts=[p-focus for p in fit]
        dist=max(max(abs(p@horizontal)/(.956*tan_x),abs(p@vertical)/(.938*tan_y))+p@view for p in pts)
        uv=[((p@horizontal)/(dist-p@view),(p@vertical)/(dist-p@view)) for p in pts]
        focus+=horizontal*((min(i[0] for i in uv)+max(i[0] for i in uv))*.5*dist)
        focus+=vertical*((min(i[1] for i in uv)+max(i[1] for i in uv))*.5*dist)
    cam.location=focus+view*dist;cam.rotation_euler=q.to_euler();bpy.context.view_layer.update()


frames=[int(f) for f in args.frames.split(',')] if args.frames else range(1,scene.frame_end+1)
for f in frames:
    scene.frame_set(f);bpy.context.view_layer.update()
    set_reins(f);position_camera(f)
    scene.render.filepath=str(args.output/f'{args.shot}-{f:04d}.png')
    bpy.ops.render.render(write_still=True)
    if f==frames[0]:
        coord=world_to_camera_view(scene,cam,nose.matrix_world.translation)
        proof={'shot':args.shot,'frame':f,'pairCount':4,'lead':'Rudolph','deer':len(bodies),'dynamicStraps':len(links),'nose':[coord.x,1-coord.y],
               'heads':[[pt.x,1-pt.y] for pt in [world_to_camera_view(scene,cam,ob.parent.matrix_world@ob.parent.pose.bones['head'].head) for ob in bodies]]}
        (args.output/(args.shot+'-formation.json')).write_text(json.dumps(proof,indent=2))
print(json.dumps({'shot':args.shot,'device':scene.cycles.device,'frames':list(frames),'deer':len(bodies),'bones':len(rig0.data.bones)}))

