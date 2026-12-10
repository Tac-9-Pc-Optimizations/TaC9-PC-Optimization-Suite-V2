"""Build with Blender 5.2: blender -b -P blender/build-studio.py -- globe|master [--preview]."""
import argparse
import ast
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Euler, Vector


HERE = Path(__file__).resolve().parent
ASSETS = HERE.parent / "assets"
WIDTH, HEIGHT = 1672, 941
CAMERA_DEPTH = HEIGHT * .005 / math.tan(math.radians(17))
GLOBE_DEPTH = -2.25
GLOBE_SCALE = (CAMERA_DEPTH + GLOBE_DEPTH) / 7.3 * .5
FPS = 60


def collection(name):
    group = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(group)
    return group


def move_to(obj, group):
    for old in list(obj.users_collection):
        old.objects.unlink(obj)
    group.objects.link(obj)
    return obj


def empty(name, group):
    obj = bpy.data.objects.new(name, None)
    group.objects.link(obj)
    obj.empty_display_size = .18
    return obj


def material(name, color, metallic, roughness, coat=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Coat Weight"].default_value = coat
    shader.inputs["Coat Roughness"].default_value = .13
    return mat


def image_material(name, image, metal=0, emission=.7):
    mat = material(name, (.7, .7, .7), metal, .29, .4 if metal else 0)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image
    tex.interpolation = 'Linear'
    links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
    links.new(tex.outputs['Color'], bsdf.inputs['Emission Color'])
    bsdf.inputs['Emission Strength'].default_value = emission
    return mat


def mesh_object(name, vertices, faces, group, mat, parent=None, uvs=None):
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    group.objects.link(obj)
    data.materials.append(mat)
    if parent is not None:
        obj.parent = parent
    for poly in data.polygons:
        poly.use_smooth = True
    if uvs is not None:
        uv = data.uv_layers.new(name="Original TaC9 artwork UV")
        for loop in data.loops:
            uv.data[loop.index].uv = uvs[loop.vertex_index]
    return obj


def original_globe(group,filename="tac9-globe.glb"):
    before=set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(ASSETS/filename))
    imported=set(bpy.data.objects)-before
    root=next(o for o in imported if o.name.startswith("TaC9 Globe Rotation"))
    for obj in imported: move_to(obj,group)
    return root, imported


def aim(obj,target=(0,0,0)):
    obj.rotation_euler=(Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()


def camera_and_lights(scene):
    group=collection("Studio • camera and practical reflections")
    camera=bpy.data.objects.new("Camera • master 16×9",bpy.data.cameras.new("34° vertical lens"))
    group.objects.link(camera); camera.location=(0,-CAMERA_DEPTH,0);aim(camera)
    camera.data.sensor_fit='VERTICAL';camera.data.sensor_height=32
    camera.data.lens=16/math.tan(math.radians(17))
    scene.camera=camera
    lights=[("Softbox • upper left",(-5,-7,7),950,(1,.89,.73),6),
            ("Cool strip • camera right",(6,-4,4),680,(.34,.63,1),5),
            ("Gold edge strip",(-3,2,3),680,(1,.64,.23),3),
            ("Front fill",(1,-8,-1),260,(1,.94,.88),5)]
    for name,pos,energy,col,size in lights:
        data=bpy.data.lights.new(name,'AREA');data.energy=energy;data.shape='RECTANGLE';data.size=size;data.size_y=size*.45;data.color=col
        light=bpy.data.objects.new(name,data);group.objects.link(light);light.location=pos;aim(light,(0,GLOBE_DEPTH,0))
    scene.world=bpy.data.worlds.new("Dark studio • neutral reflections")
    scene.world.use_nodes=True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value=(.20,.22,.27,1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value=.32
    scene.view_settings.view_transform='Standard'


def backdrop(group):
    image=bpy.data.images.load(str(ASSETS/"honeycomb-clean-v3.png"),check_existing=True)
    mat=bpy.data.materials.new("Photographed gunmetal • honeycomb plate");mat.use_nodes=True
    tree=mat.node_tree;tree.nodes.clear()
    tex=tree.nodes.new('ShaderNodeTexImage');tex.image=image
    emit=tree.nodes.new('ShaderNodeEmission');tree.links.new(tex.outputs['Color'],emit.inputs['Color'])
    output=tree.nodes.new('ShaderNodeOutputMaterial')
    tree.links.new(emit.outputs[0],output.inputs['Surface'])
    w,h=HEIGHT*16/900,HEIGHT/100
    plate=mesh_object("Original metal honeycomb • camera registered",
        [(-w/2,.001,-h/2),(w/2,.001,-h/2),(w/2,.001,h/2),(-w/2,.001,h/2)],
        [(0,1,2,3)],group,mat,uvs=[(0,0),(1,0),(1,1),(0,1)])
    # A solid registered background still shows through after the last liquid drains.
    back=plate.copy();back.data=plate.data.copy();back.data.materials[0]=mat.copy()
    back.name="Recessed original metal • visible as liquid drains";group.objects.link(back)
    back.location.y=.56;back.scale=(1+.56/CAMERA_DEPTH,1,1+.56/CAMERA_DEPTH)
    aperture=np.zeros((HEIGHT,WIDTH),np.float32)
    for cell in json.loads((ASSETS/"honey-premium-cells.json").read_text())['sources']:
        top=cell["mappedRect"][1];bottom=cell["mappedNeck"][1]
        samples=np.asarray(cell['openingRows']);sample_y=np.linspace(top,bottom,len(samples))
        for y in range(max(0,math.floor(top)),min(HEIGHT,math.ceil(bottom))):
            if y+.5<top or y+.5>bottom:continue
            left=np.interp(y+.5,sample_y,samples[:,0]);right=np.interp(y+.5,sample_y,samples[:,1])
            xs=np.arange(max(0,math.floor(left)),min(WIDTH,math.ceil(right)))
            aperture[y,xs]=np.maximum(aperture[y,xs],np.maximum(0,np.minimum(xs+1,right)-np.maximum(xs,left)))
    stencil=bpy.data.images.new("19 registered metal apertures",WIDTH,HEIGHT,alpha=False)
    pixels=np.repeat(aperture[::-1,:,None],4,axis=2);pixels[:,:,3]=1
    stencil.pixels.foreach_set(pixels.ravel());stencil.pack()
    tex=tree.nodes.new('ShaderNodeTexImage');tex.image=stencil
    mix=tree.nodes.new('ShaderNodeMixShader');clear=tree.nodes.new('ShaderNodeBsdfTransparent')
    tree.links.new(tex.outputs['Color'],mix.inputs[0]);tree.links.new(emit.outputs[0],mix.inputs[1])
    tree.links.new(clear.outputs[0],mix.inputs[2]);tree.links.new(mix.outputs[0],output.inputs['Surface'])
    return plate


def optical_material(obj,coords,cell,idx):
    # Use the isolated photometric bake from the same editable reservoir,
    # registered by horizontal cross-section just like the Suite's film.
    left,top,width,_=cell['mappedRect'];lip=cell['mappedNeck'][1]
    h=lip-top
    rows=np.asarray(cell['openingRows']);v=np.clip(.5-coords[:,1]*width/(2*h),0,1)
    ar=np.linspace(0,1,len(rows));l=np.interp(v,ar,rows[:,0]);r=np.interp(v,ar,rows[:,1])
    x=left+(.5+.5*coords[:,0])*width
    u=np.clip((x-l)/np.maximum(.02,r-l),.002,.998)
    uv=np.column_stack([((idx%5)+u)/5,(3-idx//5+np.clip(1-v,.002,.998))/4])
    coords=obj.data.uv_layers.new(name='Isolated Cycles reservoir photograph')
    indices=np.empty(len(obj.data.loops),np.int32)
    obj.data.loops.foreach_get('vertex_index',indices)
    coords.data.foreach_set('uv',uv[indices].astype(np.float32).ravel())
    for slot in obj.material_slots:
        if not slot.material:continue
        mat=slot.material.copy();slot.material=mat
        tree=mat.node_tree;out=next(n for n in tree.nodes if n.type=='OUTPUT_MATERIAL')
        prev=out.inputs['Surface'].links[0].from_socket
        layer=tree.nodes.new('ShaderNodeUVMap');layer.uv_map=coords.name
        image=tree.nodes.new('ShaderNodeTexImage')
        image.image=bpy.data.images.load(str(ASSETS/'reservoir-cycles.webp'),check_existing=True)
        tree.links.new(layer.outputs[0],image.inputs['Vector'])
        emit=tree.nodes.new('ShaderNodeEmission');emit.inputs[1].default_value=1.12
        tree.links.new(image.outputs['Color'],emit.inputs[0])
        mix=tree.nodes.new('ShaderNodeMixShader');mix.inputs[0].default_value=.90
        tree.links.new(prev,mix.inputs[1]);tree.links.new(emit.outputs[0],mix.inputs[2])
        tree.links.new(mix.outputs[0],out.inputs['Surface'])


def append_honey():
    data=json.loads((ASSETS/"honey-premium-cells.json").read_text())
    body_group=collection("Honeycomb • 19 aperture-matched liquid surfaces")
    with bpy.data.libraries.load(str(HERE.parent/"source"/"TaC9-Honey-Reservoirs.blend"),link=False) as (source, dest):
        dest.objects=[n for n in source.objects if " • " in n and any(what in n for what in ["meniscus","back of cavity","air inclusion","refracted inset"])]
    for idx,cell in enumerate(data["sources"]):
        prefix=f"{idx+1:02d}  "
        members=[o for o in dest.objects if o and o.name.startswith(prefix)]
        if not members: raise RuntimeError("Cell source library is missing "+prefix)
        left,top,width,_=cell['mappedRect']; lip=cell["mappedNeck"][1]
        parent=empty(f"Reservoir {idx+1:02d}",body_group)
        parent.rotation_euler=(math.pi/2,0,0)
        parent.location=((left+width/2-WIDTH/2)*.01,-.01,(HEIGHT/2-(top+lip)/2)*.01)
        parent.scale=(width*.005,)*3
        for obj in members:
            body_group.objects.link(obj);obj.parent=parent
            if "back of cavity" in obj.name:obj.visible_camera=False
            if obj.type=='MESH':
                if obj.data.users>1:obj.data=obj.data.copy()
                co=np.empty(len(obj.data.vertices)*3,np.float32);obj.data.vertices.foreach_get('co',co)
                m=np.array(obj.matrix_basis);local=co.reshape(-1,3)@m[:3,:3].T+m[:3,3]
                if "meniscus" in obj.name:optical_material(obj,local,cell,idx)
                size=width*.005
                # The splash cell boundaries are screen-registered. Correct
                # physical meniscus depth for camera parallax at the wall edges.
                parallax=1+(parent.location.y-local[:,2]*size)/CAMERA_DEPTH
                local[:,0]=((parent.location.x+local[:,0]*size)*parallax-parent.location.x)/size
                local[:,1]=((parent.location.z+local[:,1]*size)*parallax-parent.location.z)/size
                co=(local-m[:3,3])@np.linalg.inv(m[:3,:3]).T
                obj.data.vertices.foreach_set('co',co.astype(np.float32).ravel())
                obj.data.update()
        original=parent.location.copy()
        lip_z=(HEIGHT/2-lip)*.01
        lip_x=(cell['mappedNeck'][0]-WIDTH/2)*.01
        for frame in range(0,370,4):
            load=smooth(3.46+.20*(idx%5)/4,5.82+.15*(idx%7)/6,frame/FPS)
            remaining=1-.998*load
            parent.scale=(width*.005*(1-.67*load),width*.005*remaining,width*.005*(1-.9*load))
            parent.location=(original.x+(lip_x-original.x)*load,original.y,lip_z+(original.z-lip_z)*remaining)
            parent.keyframe_insert('scale',frame=frame);parent.keyframe_insert('location',frame=frame)
    with bpy.data.libraries.load(str(HERE/"overflow-pendants.blend"),link=False) as (source,dest):
        dest.collections=["TaC9 | Overflowing Honey"]
    bpy.context.scene.collection.children.link(dest.collections[0])


def smooth(a,b,value):
    t=min(1,max(0,(value-a)/(b-a)))
    return t*t*t*(t*(t*6-15)+10)


def frame_pose(t):
    arrive=smooth(0,1.1,t);burst=smooth(5.9,6.275,t)*(1-smooth(6.275,8.5,t));dive=smooth(6.65,9.55,t)
    start,end,brake=3.5,5.9,6.65
    spin=min(end-start,max(0,t-start));accel=(10-.78)/(end-start)
    turn_in=min(1,max(0,(t-.62)/1.24))
    travel=1.24*(turn_in**3-.5*turn_in**4)+max(0,t-.62-1.24)
    angle=-travel*.78-.5*accel*spin*spin
    if t>end:
        length=brake-end
        end_angle=-(end-.62-.62)*.78-.5*accel*(end-start)**2
        target=round((end_angle-10*length*.5)/math.tau)*math.tau
        b=min(1,(t-end)/length)
        angle=end_angle-((3*b*b-2*b**3)*(end_angle-target)+(b-2*b*b+b**3)*10*length)
    scale=(.98+arrive*.02+dive*.35+burst*.12)*7.3/(7.3*(1-dive*.965)+(1-arrive)*.85)
    return angle,scale


def animate(group):
    rig=empty("TaC9 • arrival, slow spin, acceleration and camera push",group)
    for obj in list(group.objects):
        if obj!=rig and obj.parent is None: obj.parent=rig
    rig.location=(0,GLOBE_DEPTH,0)
    for frame in range(592):
        t=frame/FPS;angle,scale=frame_pose(t)
        rig.rotation_euler=(-.035*(1-smooth(5.9,6.65,t)),0,angle)
        rig.scale=(GLOBE_SCALE*scale,)*3
        rig.keyframe_insert("rotation_euler",frame=frame);rig.keyframe_insert("scale",frame=frame)
    return rig


def animated_finish(group,rig):

    for obj in list(group.objects):
        if 'tac9EnergyTier' in obj:
            tier=obj['tac9EnergyTier'];blue=obj['tac9EnergyColor']=='blue'
            mat=bpy.data.materials.new("Contour-following trim • "+obj.name);mat.use_nodes=True
            nodes,links=mat.node_tree.nodes,mat.node_tree.links;nodes.clear()
            coord=nodes.new('ShaderNodeTexCoord');coord.object=rig
            xyz=nodes.new('ShaderNodeSeparateXYZ');links.new(coord.outputs['Object'],xyz.inputs[0])
            phi=nodes.new('ShaderNodeMath');phi.operation='ARCTAN2'
            links.new(xyz.outputs['Z'],phi.inputs[0]);links.new(xyz.outputs['X'],phi.inputs[1])
            sweep=nodes.new('ShaderNodeMath');sweep.operation='MULTIPLY_ADD';sweep.inputs[1].default_value=3
            links.new(phi.outputs[0],sweep.inputs[0])
            phase=float(obj.get('tac9ArcPhase',0))
            sweep.inputs[2].driver_add('default_value').driver.expression=f"{phase:.6f}-frame*.035"
            sin=nodes.new('ShaderNodeMath');sin.operation='SINE';links.new(sweep.outputs[0],sin.inputs[0])
            shift=nodes.new('ShaderNodeMath');shift.operation='MULTIPLY_ADD';shift.inputs[1].default_value=.5;shift.inputs[2].default_value=.5
            links.new(sin.outputs[0],shift.inputs[0]);power=nodes.new('ShaderNodeMath');power.operation='POWER';power.inputs[1].default_value=13
            links.new(shift.outputs[0],power.inputs[0]);gain=nodes.new('ShaderNodeMath');gain.operation='MULTIPLY_ADD'
            gain.inputs[1].default_value={'aura':.10,'halo':.047,'core':.72}.get(tier,.09)
            gain.inputs[2].default_value=.022 if tier=='core' else .003
            links.new(power.outputs[0],gain.inputs[0])
            lit=nodes.new('ShaderNodeEmission')
            lit.inputs[0].default_value=(.008,.34,1,1) if blue else (1,.53,.012,1)
            lit.inputs[1].default_value=2.5 if tier=='core' else 1.1
            mix=nodes.new('ShaderNodeMixShader');links.new(gain.outputs[0],mix.inputs[0])
            links.new(nodes.new('ShaderNodeBsdfTransparent').outputs[0],mix.inputs[1]);links.new(lit.outputs[0],mix.inputs[2])
            links.new(mix.outputs[0],nodes.new('ShaderNodeOutputMaterial').inputs[0])
            obj.data.materials.clear();obj.data.materials.append(mat)


def reveal_workspace_matte(scene):
    # Editor render outputs transparent glass over a user's composition. The
    # shipping WebView paints and accepts input on the actual Windows workspace.
    scene.render.film_transparent=True
    for obj in scene.objects:
        if obj.type!='MESH':continue
        obj.keyframe_insert('visible_camera',frame=0)
        obj.visible_camera=False
        obj.keyframe_insert('visible_camera',frame=484)
    for mat in set(m for obj in scene.objects if obj.type=='MESH' for m in obj.data.materials if m and m.use_nodes):
        tree=mat.node_tree
        out=next((n for n in tree.nodes if n.type=='OUTPUT_MATERIAL' and n.is_active_output),None)
        if out is None or not out.inputs['Surface'].links:continue
        original=out.inputs['Surface'].links[0].from_socket
        mix=tree.nodes.new('ShaderNodeMixShader');mix.label="Reveal live Suite"
        mix.inputs[0].driver_add('default_value').driver.expression="min(1,max(0,(frame-432)/51))"
        tree.links.new(original,mix.inputs[1]);tree.links.new(tree.nodes.new('ShaderNodeBsdfTransparent').outputs[0],mix.inputs[2])
        tree.links.new(mix.outputs[0],out.inputs['Surface'])


def window_glass():
    group=collection("Glass • airborne honey, contact and falling splats")
    hi=ASSETS/'glass-honey-atlas-2160.png'
    atlas=bpy.data.images.load(str(hi if hi.exists() else ASSETS/'glass-honey-atlas.png'),check_existing=True)
    code=(HERE.parent/'glass-honey.js').read_text(encoding='utf8')
    hits=ast.literal_eval(code.split('const hits = ')[1].split(';',1)[0])
    cols=round(2*atlas.size[0]/atlas.size[1]);tile=1/cols
    mat=bpy.data.materials.new("Camera glass • baked optical honey");mat.use_nodes=True
    tree=mat.node_tree;tree.nodes.clear()
    tex=tree.nodes.new('ShaderNodeTexImage');tex.image=atlas;tex.extension='CLIP'
    emit=tree.nodes.new('ShaderNodeEmission');tree.links.new(tex.outputs['Color'],emit.inputs['Color'])
    mix=tree.nodes.new('ShaderNodeMixShader');tree.links.new(tex.outputs['Alpha'],mix.inputs[0])
    tree.links.new(tree.nodes.new('ShaderNodeBsdfTransparent').outputs[0],mix.inputs[1]);tree.links.new(emit.outputs[0],mix.inputs[2])
    tree.links.new(mix.outputs[0],tree.nodes.new('ShaderNodeOutputMaterial').inputs[0])
    for i,(u,v,scale,color,shape,delay,flight,hold,flip) in enumerate(hits):
        depth=1.9+.003*i
        viewport_h=2*depth*math.tan(math.radians(17))
        for airborne in [True,False]:
            col=5 if airborne else shape
            xl=col*tile;xr=(col+1)*tile;bottom=.5*(1-color)
            uv=[(xl,bottom),(xr,bottom),(xr,bottom+.5),(xl,bottom+.5)]
            obj=mesh_object(f"{i+1:02d} / "+("in flight" if airborne else "on the glass"),[(-.5,0,-.5),(.5,0,-.5),(.5,0,.5),(-.5,0,.5)],[(0,1,2,3)],group,mat,uvs=uv)
            obj.visible_shadow=False
            for frame in range(0,592,2):
                t=frame/FPS;age=t-5.88-delay;touch=age-flight
                show=age>=0 and (touch<.065 if airborne else touch>=0) and t<9.80
                obj.hide_render=not show;obj.keyframe_insert('hide_render',frame=frame)
                if not show:continue
                dx=(u-.5)*16/9;dy=v-.5
                if airborne:
                    travel=min(1,age/flight);project=travel/(3.4-2.4*travel)
                    x=dx*(.093+.907*project)+math.sin(travel*math.pi)*dy*.10
                    y=dy*(.093+.907*project)-math.sin(travel*math.pi)*.047
                    diameter=scale*(.13+.50*project);sx,sy=1.08*diameter,.59*diameter
                else:
                    release=5.88+delay+flight+hold;leave=9.755-.24*(1-v)-.10*delay
                    slide=min(1,max(0,(t-release)/(leave-release)))
                    diameter=scale*(.42+.58*smooth(0,.139,touch))
                    strain=.14*smooth(.16,.73,touch)+.95*math.sin(math.pi*slide)**1.35-.14*slide
                    x=dx+.023*flip*slide**1.6
                    y=dy+.038*smooth(.21,hold+.48,touch)+(.5-dy+diameter*.70)*slide**2.18
                    sx,sy=flip*diameter/(1+.37*strain),diameter*(1+strain)
                obj.location=(x*viewport_h,-CAMERA_DEPTH+depth,-y*viewport_h)
                obj.scale=(sx*viewport_h,1,sy*viewport_h)
                obj.keyframe_insert('location',frame=frame);obj.keyframe_insert('scale',frame=frame)


def preview(scene,name,frame,res_percent):
    scene.frame_set(frame);scene.render.resolution_percentage=res_percent
    scene.render.filepath=str(HERE/name)
    bpy.ops.render.render(write_still=True,scene=scene.name)
    scene.render.resolution_percentage=100


def main():
    args=argparse.ArgumentParser();args.add_argument('stage',choices=['globe','master']);args.add_argument('--preview',action='store_true')
    opts=args.parse_args(sys.argv[sys.argv.index('--')+1:])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene;scene.name="TaC9 • honey globe studio"
    scene.render.engine='CYCLES';scene.cycles.samples=12;scene.cycles.use_denoising=True
    scene.render.resolution_x=3840;scene.render.resolution_y=2160;scene.render.resolution_percentage=100
    scene.render.fps=FPS;scene.frame_start=0;scene.frame_end=590
    scene.render.image_settings.file_format='PNG'
    group=collection("Globe • authored TaC9 enamel, gold and sapphire")
    if opts.stage=='globe':
        import runpy
        runpy.run_path(str(HERE/'replace-cap.py'))['build']()
    root,imported=original_globe(group,"tac9-globe-studio.glb")
    root.animation_data_clear()
    sys.path.insert(0,str(HERE))
    import original_tip_motion
    photo=original_tip_motion.photograph('Authored cap • original light',ASSETS/'globe-suite-artwork.png')
    for cap in [o for o in imported if o.name.startswith(('Front curved logo','Back curved logo'))]:
        cap.data=cap.data.copy();cap.data.materials.clear();cap.data.materials.append(photo)
    camera_and_lights(scene)
    backdrop(collection("Metal honeycomb • source plate"))
    if opts.stage=='master': append_honey()
    rig=animate(group)
    animated_finish(group,rig)
    if opts.stage=='master':
        original_tip_motion.animate(group)
        reveal_workspace_matte(scene)
        window_glass()
    for frame,name in [(0,'Arrival'),(66,'Reservoirs open'),(210,'Slow wait / native readiness'),(354,'Burst'),(432,'Glass over live Suite'),(590,'Glass clear')]:
        scene.timeline_markers.new(name,frame=frame)
    scene.frame_set(88)
    scene["Playback"]="60 fps. The Suite loops the slow wait until its native workspace is ready. Live glass is composited independently during handoff."
    if opts.stage=='master':
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=='VIEW_3D': area.spaces.active.region_3d.view_perspective='CAMERA'
        bpy.ops.file.pack_all()
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.wm.save_as_mainfile(filepath=str(HERE/"TaC9-Honey-Globe-Studio.blend"),compress=True)
    if opts.preview: preview(scene,"studio-"+opts.stage+"-preview.png",88,40)


if __name__=="__main__":
    main()
