"""Render actual Blender lightning plates for the isolated TaC9 splash."""
import bpy
import json
import math
import os
import random
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUTPUT = os.path.join(ROOT, 'assets', 'splash-lightning')
os.makedirs(OUTPUT, exist_ok=True)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.samples = 48
scene.cycles.use_denoising = True
try:
    prefs = bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type = 'OPTIX'
    prefs.get_devices()
    for device in prefs.devices:
        device.use = device.type == 'OPTIX'
    scene.cycles.device = 'GPU'
except Exception:
    scene.cycles.device = 'CPU'
scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs['Color'].default_value = (0, 0, 0, 1)
scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0
scene.render.resolution_x = 2048
scene.render.resolution_y = 1024
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGB'
scene.render.film_transparent = False
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'

bpy.ops.object.camera_add(location=(0, 0, 16))
camera = bpy.context.object
camera.rotation_euler = (0, 0, 0)
camera.data.type = 'ORTHO'
camera.data.ortho_scale = 13
scene.camera = camera

# Blender's glare compositor bakes the luminous falloff, not an in-app line blur.
tree = bpy.data.node_groups.new('TaC9 lightning optical glow', 'CompositorNodeTree')
tree.interface.new_socket(name='Image', in_out='OUTPUT', socket_type='NodeSocketColor')
scene.compositing_node_group = tree
layers = tree.nodes.new('CompositorNodeRLayers')
glare = tree.nodes.new('CompositorNodeGlare')
glare.inputs['Type'].default_value = 'Fog Glow'
glare.inputs['Quality'].default_value = 'High'
glare.inputs['Threshold'].default_value = .7
glare.inputs['Strength'].default_value = 2.6
glare.inputs['Size'].default_value = .14
output = tree.nodes.new('NodeGroupOutput')
tree.links.new(layers.outputs['Image'], glare.inputs['Image'])
# Keep wide bloom from exposing rectangular plate boundaries when composited over black.
mask = tree.nodes.new('CompositorNodeEllipseMask')
mask.inputs['Position'].default_value = (.5, .5)
mask.inputs['Size'].default_value = (.86, .39)
feather = tree.nodes.new('CompositorNodeBlur')
feather.inputs['Size'].default_value = (30, 30)
multiply = tree.nodes.new('ShaderNodeMix')
multiply.data_type = 'RGBA'
multiply.blend_type = 'MULTIPLY'
multiply.inputs[0].default_value = 1
tree.links.new(mask.outputs[0], feather.inputs['Image'])
tree.links.new(glare.outputs['Image'], next(i for i in multiply.inputs if i.name == 'A' and i.bl_idname == 'NodeSocketColor'))
tree.links.new(feather.outputs['Image'], next(i for i in multiply.inputs if i.name == 'B' and i.bl_idname == 'NodeSocketColor'))
tree.links.new(next(i for i in multiply.outputs if i.bl_idname == 'NodeSocketColor'), output.inputs['Image'])


def emissive(name, color, strength):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.clear()
    shader = nodes.new('ShaderNodeEmission')
    shader.inputs['Color'].default_value = (*color, 1)
    shader.inputs['Strength'].default_value = strength
    out = nodes.new('ShaderNodeOutputMaterial')
    mat.node_tree.links.new(shader.outputs[0], out.inputs['Surface'])
    return mat


palettes = {
    'blue': (emissive('Ice-white discharge', (.78, .93, 1), 12), emissive('Blue ionized channel', (.018, .18, 1), 3.5)),
    'gold': (emissive('Warm-white discharge', (1, .91, .58), 12), emissive('Gold ionized channel', (1, .33, .012), 3.5))
}


def channel(start, end, displacement, seed, levels=6):
    rng = random.Random(seed)
    points = [Vector(start), Vector(end)]
    for _ in range(levels):
        refined = [points[0]]
        for a, b in zip(points, points[1:]):
            direction = b - a
            side = Vector((-direction.y, direction.x, 0)).normalized()
            midpoint = (a + b) * .5 + side * rng.uniform(-displacement, displacement)
            midpoint.z = rng.uniform(-.025, .025)
            refined.extend((midpoint, b))
        points = refined
        displacement *= .56
    return points


def tube(name, paths, mat, width, z):
    curve = bpy.data.curves.new(name, 'CURVE')
    curve.dimensions = '3D'
    curve.bevel_depth = width
    curve.bevel_resolution = 3
    for points, taper in paths:
        spline = curve.splines.new('POLY')
        spline.points.add(len(points) - 1)
        for i, (point, position) in enumerate(zip(spline.points, points)):
            point.co = (position.x, position.y, position.z + z, 1)
            u = i / (len(points) - 1)
            point.radius = taper * (.15 + .85 * (1 - u) ** .35)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    curve.materials.append(mat)
    return obj


groups = []
for variant in range(4):
    main = channel((-5.25, 0, 0), (5.25, 0, 0), 1.15, 9300 + variant * 51)
    paths = [(main, 1)]
    for branch in range(5):
        origin = main[12 + branch * 8]
        direction = 1 if branch % 2 else -1
        end = origin + Vector((.65 + branch * .13, direction * (1.0 + (variant + branch) % 3 * .21), 0))
        branch_points = channel(origin, end, .22, variant * 17 + branch, 4)
        paths.append((branch_points, .38 + (branch % 2) * .13))
        if branch % 2 == 0:
            fork = branch_points[7]
            paths.append((channel(fork, fork + Vector((.54, -direction * .43, 0)), .12, branch + 72, 3), .22))
    groups.append(paths)

objects = []
manifest = {'renderer': 'Blender Cycles + Fog Glow compositor', 'width': 2048, 'height': 1024,
            'start': [.096153846, .5], 'end': [.903846154, .5], 'plates': []}
for color, (core, halo) in palettes.items():
    for variant, paths in enumerate(groups):
        for obj in objects:
            bpy.data.objects.remove(obj, do_unlink=True)
        objects = [tube('Ionized sheath', paths, halo, .023, -.08), tube('Hot branching core', paths, core, .009, .08)]
        name = '%s-%d.png' % (color, variant)
        scene.render.filepath = os.path.join(OUTPUT, name)
        bpy.ops.render.render(write_still=True)
        if color == 'blue' and variant == 0:
            bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, 'blender', 'splash-lightning.blend'))
        manifest['plates'].append(name)
        print('BLENDER LIGHTNING:', name, flush=True)

# A compact, irregular discharge bloom for the transition; no circular wave or wire spokes.
for obj in objects:
    bpy.data.objects.remove(obj, do_unlink=True)
burst_paths = []
for i in range(7):
    angle = i * math.tau / 7 + .19
    distance = 1.5 + (i % 3) * .55
    endpoint = (math.cos(angle) * distance, math.sin(angle) * distance, 0)
    burst_paths.append((channel((0, 0, 0), endpoint, .29, 317 + i, 5), .75))
tube('Burst plasma sheath', burst_paths, palettes['gold'][1], .075, -.08)
tube('Burst branching core', burst_paths, palettes['blue'][0], .018, .08)
bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=.13, location=(0, 0, .15))
bpy.context.object.name = 'Emblem discharge source'
bpy.context.object.data.materials.append(emissive('Burst source', (.70, .87, 1), 55))
scene.render.resolution_x = 1024
scene.render.resolution_y = 1024
mask.inputs['Size'].default_value = (.86, .78)
camera.data.ortho_scale = 7
glare.inputs['Strength'].default_value = 3.0
glare.inputs['Size'].default_value = .48
scene.render.filepath = os.path.join(OUTPUT, 'emblem-discharge.png')
bpy.ops.render.render(write_still=True)
manifest['discharge'] = 'emblem-discharge.png'
with open(os.path.join(OUTPUT, 'manifest.json'), 'w', encoding='utf-8') as handle:
    json.dump(manifest, handle, indent=2)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, 'blender', 'emblem-discharge.blend'))
print('Blender splash lightning plates complete.', flush=True)
