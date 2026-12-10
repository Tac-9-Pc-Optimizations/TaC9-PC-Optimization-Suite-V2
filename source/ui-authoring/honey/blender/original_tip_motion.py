"""Animate the original photographed droplets on the actual Blender cap triangles."""
import math,json
from pathlib import Path
import bpy
import numpy as np
from mathutils import Vector

HERE=Path(__file__).resolve().parent
ASSETS=HERE.parent/'assets'


def smooth(a,b,v):
    t=np.clip((v-a)/(b-a),0,1)
    return t*t*(3-2*t)


def photograph(name,path):
    mat=bpy.data.materials.new(name);mat.use_nodes=True
    nodes=mat.node_tree.nodes;nodes.clear();links=mat.node_tree.links
    tex=nodes.new('ShaderNodeTexImage')
    tex.image=bpy.data.images.load(str(path),check_existing=True)
    emit=nodes.new('ShaderNodeEmission');links.new(tex.outputs['Color'],emit.inputs[0])
    links.new(emit.outputs[0],nodes.new('ShaderNodeOutputMaterial').inputs['Surface'])
    return mat


def build_tip(o,idx,cap,group,mat):
    root=np.asarray(o['rootUV']);length=(o['tipV']-root[1])*3.74
    rows=np.asarray(o['rowsUV']);segments=22;circles=20
    ys,ang,lobe=[],[],[];faces=[]
    for half in range(2):
        first=len(ys)
        for i in range(segments+1):
            for k in range(circles):
                ys.append(.5*(half+i/segments));ang.append(2*math.pi*k/circles);lobe.append(half)
                if i<segments:
                    a=first+i*circles+k;b=first+i*circles+(k+1)%circles
                    faces.append((a,b,b+circles,a+circles))
    t,theta,lobe=map(np.asarray,(ys,ang,lobe));swing=math.sin(idx*2.39)
    vu=root[1]+(o['tipV']-root[1])*t
    left=np.interp(vu,rows[:,0],rows[:,1]);right=np.interp(vu,rows[:,0],rows[:,2])
    radius=(right-left)*.5*3.74;cx=((right+left)*.5-root[0])*3.74
    original_uv=list(zip((left+right)/2+np.cos(theta)*(right-left)*.5*.945,1-vu))
    at_x,at_z=(root[0]-.5)*3.74,(.5-root[1])*3.74
    hit,at,_,_=cap.ray_cast(Vector((at_x,-3,at_z)),Vector((0,1,0)))
    if not hit:raise ValueError('Missing originating cap triangle for '+o['glyph'])
    atlevel=math.sqrt(max(.02,4-at_x*at_x-at_z*at_z))
    def coordinates(p):
        growth=smooth(.035,.685,p);pinch=smooth(.58,.755,p)
        r=radius*(1+(.07+(1.03+.12*swing)*growth-1)*smooth(0,.35,t))*(1-pinch*np.exp(-((t-.5)/.147)**2))*(1-smooth(.973,1,t))
        sag=length*t*(.036+(1.45+.28*swing-.036)*growth)
        horizontal=cx*(.28+.72*growth)
        if p>.755:
            recovery=smooth(.755,.985,p)
            uvreturn=root[1]+(o['tipV']-root[1])*np.clip(t*2,0,1)
            l=np.interp(uvreturn,rows[:,0],rows[:,1]);right=np.interp(uvreturn,rows[:,0],rows[:,2])
            rr=(right-l)*.5*3.74*(1+(.07-1)*smooth(0,.35,t*2))*(1-smooth(.973,1,t*2))
            r=np.where(lobe==0,(1-recovery)*r+recovery*rr,r)
            sag=np.where(lobe==0,(1-recovery)*sag+recovery*length*t*2*.036,sag)
            horizontal=np.where(lobe==0,(1-recovery)*horizontal+recovery*((l+right)*.5-root[0])*3.74*.28,horizontal)
            dt=(p-.755)*(1.95+.64*(.5+.5*math.sin(idx*3.1+.7)))
            flight=length*(.16*dt+4.5*dt*dt)
            release=smooth(0,.23,dt);sphere=np.clip((t-.5)*4-1,-1,1)
            bulb_v=root[1]+(o['tipV']-root[1])*.83
            bulb_l=np.interp(bulb_v,rows[:,0],rows[:,1]);bulb_r=np.interp(bulb_v,rows[:,0],rows[:,2])
            br=max((bulb_r-bulb_l)*.5*3.74,.004);show=(1-smooth(.72,1,flight/.27))*(1-smooth(.96,1,p))
            sr=np.sqrt(np.maximum(0,1-sphere*sphere))*br*show
            r=np.where(lobe==1,(1-release)*r+release*sr,r)
            sag=np.where(lobe==1,(1-release)*sag+release*(length*(1.45+.28*swing)*.8+sphere*br*(1.2-.25*release)*show)+flight,sag)
            horizontal=np.where(lobe==1,(1-release)*horizontal+release*((bulb_r+bulb_l)*.5-root[0])*3.74,horizontal)
        x=at.x+horizontal+np.cos(theta)*r;z=at.z-sag
        front=np.sqrt(np.maximum(.02,4-x*x-z*z))-atlevel+.0055+r*(.30+.67*np.sin(theta))*smooth(0,.16,t)
        return np.column_stack([x,at.y-front,z]).astype(np.float32)
    data=bpy.data.meshes.new(o['glyph']+' original falling honey')
    points=coordinates(0);data.from_pydata(points.tolist(),[],faces);data.update()
    obj=bpy.data.objects.new(cap.name+' | '+str(idx+1).zfill(2)+' '+o['glyph']+' original photographed tip',data)
    group.objects.link(obj);obj.parent=cap;data.materials.append(mat)
    obj['tac9OriginalTip']=idx;obj['rootUV']=root.tolist()
    uv=data.uv_layers.new(name='Photographed overhang')
    for loop in data.loops:uv.data[loop.index].uv=original_uv[loop.vertex_index]
    for face in data.polygons:face.use_smooth=True
    obj.shape_key_add(name='Shallow original lip')
    sk=data.shape_keys;sk.use_relative=False
    phase_samples=[.035,.18,.33,.49,.62,.685,.715,.75,.755,.80,.85,.91,.965,.99,1]
    for j,p in enumerate(phase_samples):
        key=obj.shape_key_add(name=f'{p:.3f} • drip phase')
        key.data.foreach_set('co',coordinates(p).ravel())
        key.interpolation='KEY_LINEAR'
    # An absolute shape curve interpolates among photographed profile poses.
    ranks=np.array([key.frame for key in sk.key_blocks]);phases=np.array([0]+phase_samples)
    period=1.95+.64*(.5+.5*math.sin(idx*3.1+.7));offset=(.078+idx*.38196601125)%1
    for frame in range(592):
        clock=(frame/60+offset*8)%8;p=min(1,clock/period)
        sk.eval_time=float(np.interp(p,phases,ranks))
        sk.keyframe_insert('eval_time',frame=frame)


def animate(group):
    surface=photograph('Original curved medallion • photographed wet lips',HERE/'registered-moving-tip-support.png')
    liquid=photograph('Original blue and gold liquid • measured photograph',ASSETS/'globe-suite-artwork.png')
    tips=json.loads((ASSETS/'globe-suite-relief.json').read_text())['dripOutlets']
    caps=[o for o in group.objects if o.name.startswith(('Front curved logo','Back curved logo'))]
    assert len(caps)==2
    for cap in caps:
        cap.data=cap.data.copy()
        cap.data.materials.clear();cap.data.materials.append(surface)
        for idx,tip in enumerate(tips):build_tip(tip,idx,cap,group,liquid)

