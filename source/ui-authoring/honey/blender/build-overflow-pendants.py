"""Run with Blender -b -P. Author the editable honey forms, then export the same evaluated profiles to the Suite."""
import bpy
import json
import math
from pathlib import Path
from mathutils import Vector
from mathutils.geometry import interpolate_bezier
import numpy as np


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sources = json.loads((ROOT/'assets/honey-premium-cells.json').read_text())['sources']
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.frame_start, scene.frame_end, scene.render.fps = 0, 590, 60


def collection(name,parent):
    result=bpy.data.collections.new(name)
    parent.children.link(result)
    return result


main=collection('TaC9 | Overflowing Honey',scene.collection)
controls=collection('Pendant workshop | optical cross sections and pressure',scene.collection)
controls.hide_render=True


def material(name, color):
    mat=bpy.data.materials.new(name)
    mat.diffuse_color=(*color,1)
    mat.use_nodes=True
    shader=mat.node_tree.nodes.get('Principled BSDF')
    for key,value in [('Base Color',(*color,1)),('Roughness',.135),('IOR',1.49),('Transmission Weight',.72),('Coat Weight',.38),('Coat Roughness',.09)]:
        shader.inputs[key].default_value=value
    absorption=mat.node_tree.nodes.new('ShaderNodeVolumeAbsorption')
    absorption.inputs['Color'].default_value=(*color,1)
    absorption.inputs['Density'].default_value=.52
    mat.node_tree.links.new(absorption.outputs['Volume'],mat.node_tree.nodes.get('Material Output').inputs['Volume'])
    return mat


materials=[material('TaC9 honey | molten amber',(.83,.34,.021)),material('TaC9 honey | deep sapphire',(.018,.16,.82))]
profile_knots={
 'Refilling':[(0,.14),(.10,.11),(.32,.071),(.49,.067),(.68,.098),(.78,.107),(.88,.095),(.962,.063),(.991,.031),(1,0)],
 'Heavy':[(0,.14),(.13,.101),(.33,.075),(.44,.080),(.59,.121),(.74,.176),(.80,.183),(.865,.168),(.943,.118),(.987,.061),(1,0)],
 'Pinched':[(0,.14),(.12,.103),(.28,.066),(.39,.035),(.47,.010),(.495,.004),(.53,.038),(.60,.116),(.71,.168),(.765,.181),(.835,.171),(.907,.143),(.962,.10),(.992,.047),(1,0)],
 'Broken neck':[(0,.14),(.16,.112),(.43,.080),(.66,.054),(.84,.033),(.95,.020),(.995,.007),(1,0)],
 'Drawing into globe':[(0,.14),(.12,.105),(.32,.084),(.50,.067),(.68,.066),(.81,.080),(.90,.087),(.96,.076),(.99,.050),(1,.020)],
}


def author_profile(name,knots,index):
    data=bpy.data.curves.new('Fluid contour | '+name,'CURVE')
    data.dimensions='3D'
    curve=data.splines.new('BEZIER')
    curve.bezier_points.add(len(knots)-1)
    for point,(height,radius) in zip(curve.bezier_points,knots):
        point.co=(radius,0,-height)
        point.handle_left_type=point.handle_right_type='AUTO'
    obj=bpy.data.objects.new('Contour | '+name,data)
    controls.objects.link(obj)
    obj.location.x=index*.65
    samples=[]
    for a,b in zip(curve.bezier_points,curve.bezier_points[1:]):
        samples.extend(interpolate_bezier(a.co,a.handle_right,b.handle_left,b.co,33))
    samples.sort(key=lambda co:-co.z)
    return np.maximum(0,np.interp(np.linspace(0,1,129),[-v.z for v in samples],[v.x for v in samples]))


profiles=np.array([author_profile(name,knots,i) for i,(name,knots) in enumerate(profile_knots.items())])
clock=bpy.data.objects.new('Fluid pressure and release | 240-frame cycle',None)
controls.objects.link(clock)
# At separation the former lower reservoir becomes the independent falling drop.
# It starts at the center of the attached bulb and keeps its cross section.
# The four first tracks are absolute blend weights for the editable contours above.
keyposes=[
 (0, [1,0,0,0,.45,0,0,.78,1.00]),
 (35,[1,0,0,0,.50,0,0,.78,1.00]),
 (97,[.34,.66,0,0,.76,0,0,.78,1.00]),
 (144,[0,1,0,0,.94,0,0,.78,1.00]),
 (165,[0,.46,.54,0,1.00,0,0,.78,1.00]),
 (178,[0,0,1,0,1.06,0,0,.78,1.00]),
 (179,[0,0,0,1,.529,1,.187,.80,1.45]),
 (189,[.22,0,0,.78,.441,1,.178,.93,1.37]),
 (206,[.77,0,0,.23,.397,1,.167,1.53,1.16]),
 (220,[1,0,0,0,.411,.98,.162,2.44,1.09]),
 (235,[1,0,0,0,.437,0,.159,4.14,1.06]),
 (240,[1,0,0,0,.45,0,0,.78,1.00]),
]
tracks=['Refill','Pressure','Pinch','Released ligament','Pendant length','Released bead','Released radius','Distance below lip','Falling stretch']
for frame,values in keyposes:
    for track,val in zip(tracks,values):
        clock[track]=float(val)
        clock.keyframe_insert(data_path='["'+track+'"]',frame=frame)
cycle=[]
for frame in range(241):
    scene.frame_set(frame)
    cycle.append([float(clock[track]) for track in tracks])
cycle=np.array(cycle)
assert cycle[178,2]>.999 and cycle[179,5]>.999 and cycle[0,4]<cycle[144,4], 'Blender did not evaluate the authored pressure action'
controls.hide_viewport=True


def mix(t):
    t=np.clip(t,0,1)
    return t**3*(t*(6*t-15)+10)


def middle(t,a,b):
    return float(mix((t-a)/(b-a)))


def story(seconds):
    xp=[0,1.1,3.5,5.9,6.65,9.55,9.85]
    yp=[0,1.65,4.4,8.6,10.2,13.25,14.2]
    return float(np.interp(seconds,xp,yp))


def cell_info(i,source):
    x,y,w,h=source['mappedRect']
    px,py=source['mappedNeck']
    angle=i*2.399963
    return {'period': 8 if i%5==4 else 4,'offset': .012 if i==1 else ((i*.381966+.13)%1),
            'length':.81+.31*(.5+.5*math.sin(angle+.74)), 'body':.94+.18*(.5+.5*math.cos(angle)),
            'anchor':[(px-836)*.01,-.05,(470.5-py)*.01],'width':w*.01}


def mesh_object(name,vertices,faces,mat):
    data=bpy.data.meshes.new(name)
    data.from_pydata(vertices.tolist(),[],faces)
    data.update()
    for face in data.polygons: face.use_smooth=True
    obj=bpy.data.objects.new(name,data)
    main.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


u=np.linspace(0,1,49)[:,None,None]
theta=np.linspace(0,math.tau,18,endpoint=False)[None,:,None]
faces=[(i*18+j,i*18+(j+1)%18,(i+1)*18+(j+1)%18,(i+1)*18+j) for i in range(48) for j in range(18)]
def shape_at(frame,info,i):
    elapsed=frame/60
    age=story(elapsed)
    k=((elapsed/info['period']+info['offset'])%1)*240
    q=cycle[int(k)]*(1-k%1)+cycle[int(k)+1]*(k%1)
    reach=middle(age,4.4+i%5*.13,6.42+i%5*.12)
    release=middle(age,7.71+i%4*.09,8.48)
    appear=middle(age,i%4*.035,i%4*.035+.72)
    anchor=np.array(info['anchor'])
    w=info['width']
    rest=anchor+[0,-.015,-q[4]*w*info['length']]
    direction=anchor[[0,2]].copy()
    direction/=max(.001,np.linalg.norm(direction))
    target=np.array([direction[0]*1.47,-.59,direction[1]*1.47])
    end=rest*(1-reach)+target*reach
    cp1=anchor+(rest-anchor)*(.35+.67*reach)
    guide=target+np.array([direction[0]*1.52-direction[1]*.82*math.sin(i*2.399963),-.2,direction[1]*1.52+direction[0]*.82*math.sin(i*2.399963)])
    cp2=(rest+(anchor-rest)*.30)*(1-reach)+guide*reach
    t=release+(1-release)*u
    center=(1-t)**3*anchor+3*(1-t)**2*t*cp1+3*(1-t)*t*t*cp2+t**3*end
    tangent=3*(1-t)**2*(cp1-anchor)+6*(1-t)*t*(cp2-cp1)+3*t*t*(end-cp2)
    tangent/=np.maximum(1.e-8,np.linalg.norm(tangent,axis=2,keepdims=True))
    side=np.cross(tangent,[0,-1,0])
    side/=np.maximum(1.e-8,np.linalg.norm(side,axis=2,keepdims=True))
    front=np.cross(side,tangent)
    weights=np.maximum(q[:4],0); weights/=max(.001,weights.sum())
    outline=weights@profiles[:4]*(1-reach)+profiles[4]*reach
    radius=np.interp(u[:,0,0],np.linspace(0,1,129),outline)[:,None,None]*w
    radius*=appear*(1-release)*(1+(info['body']-1)*u)
    vertices=(center+(side*np.cos(theta)+front*np.sin(theta))*radius).reshape((-1,3))
    bead_strength=q[5]*appear*(1-reach)
    bead_scale=w*q[6]*info['body']*bead_strength
    bead_pos=anchor+[0,-.016,-q[7]*info['length']*w]
    return vertices,bead_pos,(bead_scale,bead_scale,bead_scale*q[8])


params=[]
for i,source in enumerate(sources):
    info=cell_info(i,source)
    params.append({name:round(val,6) for name,val in info.items() if name not in ['anchor','width']})
    mat=materials[int(source['color'])]
    obj=mesh_object(f'Outlet {i+1:02} | weighted pendant',shape_at(0,info,i)[0],faces,mat)
    obj.shape_key_add(name='Basis')
    keys=obj.data.shape_keys
    keys.use_relative=False
    bpy.ops.mesh.primitive_uv_sphere_add(segments=20,ring_count=14)
    bead=bpy.context.object
    bead.name=f'Outlet {i+1:02} | detached honey'
    for coll in list(bead.users_collection): coll.objects.unlink(bead)
    main.objects.link(bead)
    bead.data.materials.append(mat)
    for face in bead.data.polygons: face.use_smooth=True
    # Retain exact break and early settling samples within the edited 60 Hz shot.
    keyframes=set(range(0,361,8))|{355,390,420,460,590}
    for frame in range(356):
        phase=(((frame/60)/info['period']+info['offset'])%1)*240
        if 176<=phase<=183: keyframes.add(frame)
    for index,frame in enumerate(sorted(keyframes)):
        verts,loc,scale=shape_at(frame,info,i)
        if index:
            key=obj.shape_key_add(name=f'Pour | frame {frame:03}')
            key.interpolation='KEY_LINEAR'
            key.data.foreach_set('co',verts.astype('float32').ravel())
        keys.eval_time=index*10
        keys.keyframe_insert(data_path='eval_time',frame=frame)
        bead.location=loc
        bead.scale=scale
        bead.keyframe_insert(data_path='location',frame=frame)
        bead.keyframe_insert(data_path='scale',frame=frame)
    scene.frame_set(0)
main['Description']='Editable 19-outlet honey surface mesh and falling drop actions. Local X/Z correspond to the measured wallpaper; normalized stage is 16.72 by 9.41.'
scene.frame_set(125)
scene.render.fps=60
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(HERE/'overflow-pendants.blend'),compress=True)
out=ROOT/'pendant-forms.js'
authored={'profiles':np.round(profiles,6).tolist(),'cycle':np.round(cycle,6).tolist(),'cells':params}
out.write_text('// Generated by Blender from blender/build-overflow-pendants.py.\nexport const PENDANT_FORMS = '+json.dumps(authored,separators=(',',':'))+';\n',encoding='utf-8')
print('AUTHORED',len(sources),'pendants;',len(cycle),'pressure frames;',len(profiles),'editable contour curves;',out)
