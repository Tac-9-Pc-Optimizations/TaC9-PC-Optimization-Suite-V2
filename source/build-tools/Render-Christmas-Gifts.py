"""Render registered transparent Cycles views of the three opening holiday gifts."""
from pathlib import Path
import argparse
import json
import math
import sys
import bpy
from mathutils import Vector

studio = Path(__file__).resolve().parents[1] / "src/christmas-studio"
sys.path.insert(0, str(studio))
from blender_gift_finish import upgrade_gift_materials

parser=argparse.ArgumentParser()
parser.add_argument("--out", type=Path, required=True)
parser.add_argument("--first", type=int, default=0)
parser.add_argument("--last", type=int, default=48)
parser.add_argument("--samples",type=int,default=48)
parser.add_argument("--save-studio-only",action='store_true')
args=parser.parse_args(sys.argv[sys.argv.index("--")+1:])
out=args.out.resolve();out.mkdir(parents=True,exist_ok=True)
manifest=json.loads((studio/"gift-registration.json").read_text())
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene.render.engine='CYCLES';scene.render.fps=60;scene.frame_start=0;scene.frame_end=48
prefs=bpy.context.preferences.addons['cycles'].preferences
prefs.compute_device_type='OPTIX';prefs.refresh_devices()
assert any(d.type=='OPTIX' for d in prefs.devices)
for device in prefs.devices:device.use=device.type=='OPTIX'
scene.cycles.device='GPU';scene.cycles.samples=args.samples
scene.cycles.use_denoising=True;scene.cycles.denoising_use_gpu=True
scene.cycles.adaptive_threshold=.022;scene.cycles.max_bounces=7
scene.cycles.diffuse_bounces=3;scene.cycles.glossy_bounces=4
scene.render.use_persistent_data=True
scene.render.resolution_x=manifest['width'];scene.render.resolution_y=manifest['height']
scene.render.resolution_percentage=100;scene.render.use_border=True;scene.render.use_crop_to_border=True
scene.render.film_transparent=True
scene.render.image_settings.file_format='PNG';scene.render.image_settings.color_mode='RGBA'
scene.render.image_settings.color_depth='8';scene.render.image_settings.compression=22
scene.view_settings.view_transform='AgX';scene.view_settings.look='AgX - Medium High Contrast'
bpy.ops.import_scene.gltf(filepath=str(studio/'christmas-gifts.glb'))
finished=upgrade_gift_materials()
assert len(finished)>=45, 'Missing gift material assignments'
roots=[bpy.data.objects['Gift_'+str(i)] for i in range(3)]
camera=bpy.data.objects['GiftCamera'];scene.camera=camera
camera.data.sensor_fit='VERTICAL';camera.data.sensor_height=32
camera.data.lens=32/(2*math.tan(math.radians(33)/2))

world=bpy.data.worlds.new('Firelit Christmas room');world.use_nodes=True;scene.world=world
world_nodes=world.node_tree.nodes
env=world_nodes.new('ShaderNodeTexEnvironment');env.image=bpy.data.images.load(str(studio/'christmas-gift-tree.webp'))
world.node_tree.links.new(env.outputs['Color'],world_nodes['Background'].inputs[0])
world_nodes['Background'].inputs['Strength'].default_value=.40
def softbox(name,position,aim,power,color,size):
    src=bpy.data.lights.new(name,'AREA');src.energy=power;src.color=color
    src.shape='DISK';src.size=size
    obj=bpy.data.objects.new(name,src);scene.collection.objects.link(obj);obj.location=position
    obj.rotation_euler=(Vector(aim)-obj.location).to_track_quat('-Z','Y').to_euler()
softbox('Fireplace amber bounce',(-2.7,-1.9,.85),(0,-.40,-1.22),173,(1,.73,.44),1.75)
softbox('Snow-light beyond window',(2.4,-.64,.9),(0,-.45,-1.2),123,(.69,.83,1),1.45)
softbox('Golden fairy lights',(.34,1.5,.44),(0,-.3,-1.4),114,(1,.73,.39),1.05)
softbox('Broad camera-side fill',(0,-3.1,.54),(0,-.32,-1.2),77,(1,.88,.72),2.2)
bpy.ops.mesh.primitive_plane_add(size=15)
skirt=bpy.context.object;skirt.name='Velvet contact shadow catcher';skirt.is_shadow_catcher=True
velvet=bpy.data.materials.new('Fir velvet bounce');velvet.diffuse_color=(.018,.075,.046,1);skirt.data.materials.append(velvet)
def show_branch(root,visible):
    root.hide_render=not visible
    for child in root.children_recursive:child.hide_render=not visible
def matrix_location(name,frame):
    scene.frame_set(frame);bpy.context.view_layer.update()
    return list(bpy.data.objects[name].matrix_world.translation)
assert (Vector(matrix_location('Lid_2',0))-Vector(matrix_location('Lid_2',48))).length>.1, 'No imported gift opening animation'
manifest['samples']=args.samples;manifest['materials']=len(finished)
if args.save_studio_only:
    scene.frame_set(0);scene.render.use_border=False
    skirt.location.z=min(root.matrix_world.translation.z for root in roots)-.003
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(out/'TaC9-Christmas-Gifts.blend'))
    sys.exit(0)
(out/'gifts.json').write_text(json.dumps(manifest,indent=2))
for i,reg in enumerate(manifest['gifts']):
    for j,root in enumerate(roots):show_branch(root,i==j)
    skirt.location.z=roots[i].matrix_world.translation.z-.003
    x,y,r,b=reg['region'];w,h=manifest['width'],manifest['height']
    scene.render.border_min_x=x/w;scene.render.border_max_x=r/w
    scene.render.border_min_y=1-b/h;scene.render.border_max_y=1-y/h
    dest=out/str(i);dest.mkdir(exist_ok=True)
    for n in range(args.first,args.last+1):
        scene.frame_set(n)
        scene.render.filepath=str(dest/f'pose-{n:02d}.png')
        bpy.ops.render.render(write_still=True)
        print(f'Gift {i} pose {n} rendered',flush=True)
