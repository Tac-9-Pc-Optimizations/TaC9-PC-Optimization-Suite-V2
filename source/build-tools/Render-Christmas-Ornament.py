"""Render the Christmas enamel ornament and its turntable with Blender Cycles."""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector


project = Path(__file__).resolve().parents[1]
studio = project / "src" / "christmas-studio"
sys.path.insert(0, str(studio))
from blender_letter_finish import finish_letters
from blender_enamel_finish import finish_shell

parser = argparse.ArgumentParser()
parser.add_argument("--output", type=Path, required=True)
parser.add_argument("--size", type=int, default=1536)
parser.add_argument("--samples", type=int, default=32)
parser.add_argument("--count", type=int, default=360)
parser.add_argument("--first", type=int, default=0)
parser.add_argument("--last", type=int, default=359)
parser.add_argument("--save-studio", action="store_true")
parser.add_argument("--room-reflections", action="store_true")
args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
if not (0 <= args.first <= args.last < args.count):
    parser.error("Frame range must fit the turntable.")
out = args.output.resolve()
out.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
devices = bpy.context.preferences.addons['cycles'].preferences
for backend in ('OPTIX','HIP','METAL','ONEAPI','CUDA'):
    try:
        devices.compute_device_type = backend
        devices.refresh_devices()
        if any(d.type == backend for d in devices.devices):
            for d in devices.devices:
                d.use = d.type == backend
            scene.cycles.device = 'GPU'
            break
    except (TypeError, RuntimeError):
        continue
scene.cycles.samples = args.samples
scene.cycles.use_denoising = True
scene.cycles.denoising_use_gpu = scene.cycles.device == 'GPU'
scene.cycles.adaptive_threshold = .015 if args.room_reflections else .025
scene.cycles.max_bounces = 6
scene.cycles.diffuse_bounces = 2
scene.cycles.glossy_bounces = 4
scene.cycles.transmission_bounces = 4
scene.render.use_persistent_data = True
scene.render.film_transparent = True
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.image_settings.color_depth = '8'
scene.render.image_settings.compression = 22
scene.render.resolution_x = scene.render.resolution_y = args.size
scene.render.resolution_percentage = 100
scene.view_settings.view_transform = 'AgX'
scene.view_settings.look = 'AgX - Medium High Contrast'
scene.view_settings.exposure = -.25

bpy.ops.import_scene.gltf(filepath=str(studio / "christmas-ornament.glb"))
models = list(bpy.context.selected_objects)
rig = bpy.data.objects.new("Ornament swivel",None)
scene.collection.objects.link(rig)
for obj in models:
    if obj.parent is None:
        obj.parent = rig
coords = bpy.data.objects.new("Enamel pattern datum",None)
scene.collection.objects.link(coords)
coords.parent = rig


def mill_marks(mat):
    tree = mat.node_tree
    nodes = tree.nodes
    bsdf = next(n for n in nodes if n.type=='BSDF_PRINCIPLED')
    bright = any(label in mat.name.lower() for label in ['bright','polished','pale'])
    bsdf.inputs['Base Color'].default_value = (.80,.57,.21,1) if bright else (.48,.25,.064,1)
    bsdf.inputs['Metallic'].default_value = .94
    anisotropy = bsdf.inputs.get('Anisotropy') or bsdf.inputs.get('Anisotropic IOR Level')
    if anisotropy is not None:
        anisotropy.default_value = .35
    uv = nodes.new('ShaderNodeTexCoord')
    uv.object = coords
    grain = nodes.new('ShaderNodeTexNoise')
    grain.inputs['Scale'].default_value = 155
    grain.inputs['Detail'].default_value = 2
    tree.links.new(uv.outputs['Object'],grain.inputs['Vector'])
    rough = nodes.new('ShaderNodeMapRange')
    rough.inputs['To Min'].default_value = .16 if bright else .22
    rough.inputs['To Max'].default_value = .28 if bright else .39
    tree.links.new(grain.outputs['Fac'],rough.inputs['Value'])
    tree.links.new(rough.outputs['Result'],bsdf.inputs['Roughness'])
    bump = nodes.new('ShaderNodeBump')
    bump.inputs['Strength'].default_value = .045
    bump.inputs['Distance'].default_value = .0011
    tree.links.new(grain.outputs['Fac'],bump.inputs['Height'])
    tree.links.new(bump.outputs['Normal'],bsdf.inputs['Normal'])


for mat in bpy.data.materials:
    name = mat.name.lower()
    if 'peppermint enamel' in name:
        lower = name.startswith('suite')
        finish_letters(mat, lower=lower, coordinate_object=coords, period=.23 if lower else .285)
    elif 'kiln-fired lacquer' in name:
        finish_shell(mat, coordinate_object=coords, fine_turning=args.room_reflections)
        # A camera-visible material pass preserves even the small counters in the
        # raised letters. The film compositor uses it for snow behind the inlay.
        tree = mat.node_tree
        tex = tree.nodes.new('ShaderNodeTexCoord')
        tex.object = coords
        split = tree.nodes.new('ShaderNodeSeparateXYZ')
        tree.links.new(tex.outputs['Object'],split.inputs[0])
        magnitude = tree.nodes.new('ShaderNodeMath')
        magnitude.operation = 'ABSOLUTE'
        tree.links.new(split.outputs['Z'],magnitude.inputs[0])
        window = tree.nodes.new('ShaderNodeMapRange')
        window.interpolation_type = 'SMOOTHERSTEP'
        window.inputs['From Min'].default_value = .48
        window.inputs['From Max'].default_value = .545
        window.inputs['To Min'].default_value = 1
        window.inputs['To Max'].default_value = 0
        tree.links.new(magnitude.outputs[0],window.inputs['Value'])
        mask = tree.nodes.new('ShaderNodeOutputAOV')
        mask.aov_name = 'EmeraldWindow'
        tree.links.new(window.outputs['Result'],mask.inputs['Value'])
    elif any(kind in name for kind in ('gold','champagne','brass','gilt')):
        mill_marks(mat)
    elif 'garnet' in name:
        node = next(n for n in mat.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
        node.inputs['Base Color'].default_value = (.32,.008,.024,1)
        node.inputs['Roughness'].default_value = .11
        node.inputs['Metallic'].default_value = .25
        node.inputs['Transmission Weight'].default_value = .42
        node.inputs['IOR'].default_value = 1.73
        node.inputs['Coat Weight'].default_value = .65

world = bpy.data.worlds.new("Jeweller's studio")
scene.world=world
world.use_nodes=True
wt = world.node_tree
env = wt.nodes.new('ShaderNodeTexEnvironment')
env_file = Path(bpy.utils.resource_path('LOCAL'))/'datafiles'/'studiolights'/'world'/'studio.exr'
env.image = bpy.data.images.load(str(env_file))
mapping=wt.nodes.new('ShaderNodeMapping')
mapping.inputs['Rotation'].default_value[2] = math.radians(108)
uv=wt.nodes.new('ShaderNodeTexCoord')
wt.links.new(uv.outputs['Generated'],mapping.inputs['Vector'])
wt.links.new(mapping.outputs['Vector'],env.inputs['Vector'])
bg=wt.nodes.get('Background')
wt.links.new(env.outputs['Color'],bg.inputs['Color'])
bg.inputs['Strength'].default_value = .35


def aim(obj, target):
    obj.rotation_euler = (Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()


def softbox(name, position, target, color, watts, width, height):
    light = bpy.data.lights.new(name,type='AREA')
    light.energy=watts
    light.color=color
    light.shape='RECTANGLE'
    light.size=width
    light.size_y=height
    obj=bpy.data.objects.new(name,light)
    scene.collection.objects.link(obj)
    obj.location=position
    aim(obj,target)


softbox("Warm silk key",(-3.6,-3.0,4.2),(0,0,.25),(1,.84,.66),370,2.2,3.5)
softbox("Cool edge strip",(3.1,-.8,1.9),(0,0,.25),(.70,.87,1),260,.55,3.5)
softbox("Crown rim",(-.3,1.8,3.4),(0,0,.65),(1,.76,.48),340,1.8,1.1)
softbox("Soft lower bounce",(-1.7,-2.8,-1.8),(0,0,-.35),(.88,.91,1),95,2.5,1.1)
softbox("Garnet edge",(2.3,1.1,-.4),(0,0,0),(1,.39,.26),85,.45,2.2)
if args.room_reflections:
    # The polished edges and glass see a room full of practical lamps. A card
    # outside camera visibility keeps those sources registered in world space
    # as each engraved surface turns past them.
    card_mat = bpy.data.materials.new("Christmas lodge reflected in enamel and gilt")
    card_mat.use_nodes = True
    tree = card_mat.node_tree
    tree.nodes.clear()
    image = tree.nodes.new('ShaderNodeTexImage')
    image.image = bpy.data.images.load(str(studio / 'christmas-gift-tree.webp'))
    lum = tree.nodes.new('ShaderNodeRGBToBW')
    tree.links.new(image.outputs['Color'], lum.inputs[0])
    gain = tree.nodes.new('ShaderNodeMapRange')
    gain.interpolation_type = 'SMOOTHERSTEP'
    gain.inputs['From Min'].default_value = .12
    gain.inputs['From Max'].default_value = .82
    gain.inputs['To Min'].default_value = .23
    gain.inputs['To Max'].default_value = 8.5
    tree.links.new(lum.outputs[0], gain.inputs['Value'])
    emit = tree.nodes.new('ShaderNodeEmission')
    tree.links.new(image.outputs['Color'], emit.inputs['Color'])
    tree.links.new(gain.outputs['Result'], emit.inputs['Strength'])
    surface = tree.nodes.new('ShaderNodeOutputMaterial')
    tree.links.new(emit.outputs[0], surface.inputs['Surface'])
    bpy.ops.mesh.primitive_plane_add(size=2, location=(-.58,-3.8,.4))
    reflector = bpy.context.object
    reflector.name = "Reflected tree lights, fire and snowy window"
    reflector.rotation_euler = (Vector((0,0,.1))-reflector.location).to_track_quat('Z','Y').to_euler()
    reflector.scale = (5.3,2.98,1)
    reflector.data.materials.append(card_mat)
    reflector.visible_camera = False
    reflector.visible_diffuse = False
    reflector.visible_shadow = False
    reflector.visible_transmission = False
    # Leave a small broad highlight for the spun metal, and let the tree and
    # the cool pane break up the rest of the previously uniform reflections.
    bpy.data.lights['Warm silk key'].energy = 285
    bpy.data.lights['Cool edge strip'].energy = 180
    bpy.data.lights['Soft lower bounce'].energy = 61
camera_data=bpy.data.cameras.new("Ornament portrait")
camera=bpy.data.objects.new("Ornament portrait",camera_data)
scene.collection.objects.link(camera)
camera.location=(0,-6.18,.15)
center_z=.09
span=2.55
camera_data.type='ORTHO'
camera_data.ortho_scale=span
aim(camera,(0,0,center_z))
scene.camera=camera

aov = bpy.context.view_layer.aovs.add()
aov.name = 'EmeraldWindow'
aov.type = 'VALUE'
compositor=bpy.data.node_groups.new("Ornament beauty and snow window",'CompositorNodeTree')
scene.compositing_node_group=compositor
compositor.interface.new_socket(name='Image',in_out='OUTPUT',socket_type='NodeSocketColor')
final=compositor.nodes.new('NodeGroupOutput')
passes=compositor.nodes.new('CompositorNodeRLayers')
compositor.links.new(passes.outputs['Image'],final.inputs['Image'])
mask_out=compositor.nodes.new('CompositorNodeOutputFile')
mask_out.directory=str(out/'masks')
mask_out.file_name='mask-####'
mask_out.format.media_type='IMAGE'
mask_out.format.file_format='PNG'
mask_out.format.color_mode='BW'
mask_out.format.color_depth='8'
mask_out.save_as_render=False
item=mask_out.file_output_items.new('FLOAT','Snow')
item.save_as_render=False
compositor.links.new(passes.outputs['EmeraldWindow'],mask_out.inputs['Snow'])

# A reusable source studio also records the complete rotation with linear interpolation.
scene.render.fps=60
rig.rotation_mode='XYZ'
for frame, yaw in ((0,0),(args.count,2*math.pi)):
    rig.rotation_euler[2] = yaw
    rig.keyframe_insert(data_path="rotation_euler",index=2,frame=frame)
action=rig.animation_data.action
for channelbag in action.layers[0].strips[0].channelbags:
    for curve in channelbag.fcurves:
        for key in curve.keyframe_points:
            key.interpolation='LINEAR'
scene.frame_start=0
scene.frame_end=args.count-1
scene.frame_set(0)
if args.save_studio:
    bpy.ops.file.pack_all()
    scene.render.filepath="//turntable/frame-"
    bpy.ops.wm.save_as_mainfile(filepath=str(out.parent/"TaC9-Christmas-Ornament.blend"))

metadata=dict(count=args.count,width=args.size,height=args.size,spanY=span,centerY=center_z,
              firstYawDeg=0,direction=1,renderer="Blender Cycles",palette="candy-cane",
              maskPattern="masks/mask-{index:04d}Snow.png")
if args.room_reflections:
    metadata['lighting'] = 'Christmas lodge practicals'
(out/"turntable.json").write_text(json.dumps(metadata,indent=2))
scene.render.filepath=str(out/"frame-")
scene.frame_start=args.first
scene.frame_end=args.last
bpy.ops.render.render(animation=True)
