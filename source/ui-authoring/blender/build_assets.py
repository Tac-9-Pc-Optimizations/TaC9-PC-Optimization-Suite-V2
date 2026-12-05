"""Generate the isolated TaC9 visual-test assets in portable Blender."""
import bpy
import math
import os
import random
import sys
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, 'assets')
FONT = bpy.data.fonts.load(os.path.join(ASSETS, 'fonts', 'BarlowCondensed-BlackItalic.ttf'))
random.seed(9)


def material(name, color, metallic=0.0, roughness=0.4, emission=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    node = mat.node_tree.nodes.get('Principled BSDF')
    node.inputs['Base Color'].default_value = (*color, 1)
    node.inputs['Metallic'].default_value = metallic
    node.inputs['Roughness'].default_value = roughness
    if emission:
        node.inputs['Emission Color'].default_value = (*color, 1)
        node.inputs['Emission Strength'].default_value = emission
    return mat


def cube(name, location, scale, mat, bevel=0.06):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new('Machined edge', 'BEVEL')
        mod.width = bevel
        mod.segments = 4
        obj.modifiers.new('Weighted normals', 'WEIGHTED_NORMAL')
    return obj


def cylinder(name, location, radius, depth, mat, vertices=96):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth,
                                      location=location, rotation=(math.pi/2, 0, 0))
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    mod = obj.modifiers.new('Edge radius', 'BEVEL')
    mod.width = .022
    mod.segments = 3
    obj.modifiers.new('Weighted normals', 'WEIGHTED_NORMAL')
    return obj


def torus(name, location, radius, thickness, mat):
    bpy.ops.mesh.primitive_torus_add(major_radius=radius, minor_radius=thickness,
        major_segments=96, minor_segments=12, location=location, rotation=(math.pi/2, 0, 0))
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    for face in obj.data.polygons:
        face.use_smooth = True
    return obj


def text(name, body, location, size, mat, depth=.025, align='CENTER'):
    curve = bpy.data.curves.new(name, 'FONT')
    curve.body = body
    curve.font = FONT
    curve.size = size
    curve.align_x = align
    curve.align_y = 'CENTER'
    curve.extrude = depth
    curve.bevel_depth = .009 if depth else 0
    curve.bevel_resolution = 3
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    obj.rotation_euler = (math.pi/2, 0, 0)
    curve.materials.append(mat)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    obj.select_set(False)
    return obj


def reset():
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 96
    scene.cycles.use_denoising = True
    scene.cycles.transparent_max_bounces = 16
    try:
        prefs = bpy.context.preferences.addons['cycles'].preferences
        prefs.compute_device_type = 'OPTIX'
        prefs.get_devices()
        gpu = False
        for device in prefs.devices:
            device.use = device.type == 'OPTIX'
            gpu = gpu or device.use
        scene.cycles.device = 'GPU' if gpu else 'CPU'
        print('RENDER DEVICE:', scene.cycles.device, flush=True)
    except Exception:
        scene.cycles.device = 'CPU'
    scene.world.color = (.18, .18, .18)
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value = (.085, .095, .11, 1)
    scene.world.node_tree.nodes['Background'].inputs[1].default_value = .45
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.view_settings.view_transform = 'AgX'
    scene.render.film_transparent = False
    scene.render.resolution_percentage = 100
    return scene


def light(name, location, target, power, color, size, size_y=None):
    data = bpy.data.lights.new(name, 'AREA')
    data.energy = power
    data.color = color
    data.shape = 'RECTANGLE'
    data.size = size
    data.size_y = size if size_y is None else size_y
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    obj.rotation_euler = (Vector(target)-obj.location).to_track_quat('-Z', 'Y').to_euler()


def camera(location, target, lens=48):
    bpy.ops.object.camera_add(location=location)
    cam = bpy.context.object
    cam.rotation_euler = (Vector(target)-cam.location).to_track_quat('-Z', 'Y').to_euler()
    cam.data.lens = lens
    bpy.context.scene.camera = cam


def studio(target=(0, 0, 0)):
    light('Large softbox', (0, -5, 6), target, 950, (.84, .91, 1), 5, 2)
    light('Blue rim', (-4, 1, 3), target, 850, (.12, .48, 1), 3, 4)
    light('Warm edge', (5, -1, 2), target, 1000, (1, .77, .32), 3, 4)
    light('Face fill', (0, -6, .5), target, 280, (1, 1, 1), 4, 1)


def render(scene, name, width, height):
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.filepath = os.path.join(ASSETS, name + '.png')
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, 'blender', name + '.blend'))
    bpy.ops.render.render(write_still=True)
    print('RENDERED:', name, flush=True)


black = material('Anodized graphite', (.022, .026, .031), .82, .30)
silver = material('Bead blasted titanium', (.47, .53, .59), .88, .26)
chrome = material('Letter face chrome', (.8, .85, .91), .92, .20)
gold = material('Satin brass', (.52, .34, .075), .86, .27)
blue = material('Anodized blue', (.015, .20, .44), .80, .24)
cyan = material('Blue light guide', (.025, .44, 1), .25, .25, 1.4)
amber = material('Amber light guide', (1, .67, .13), .25, .25, .8)
floor = material('Studio graphite', (.032, .035, .040), .28, .34)
rubber = material('Matte rotor', (.014, .017, .019), .32, .38)

# Preserve the established TaC9 globe and original artwork on curved front/back faces.
scene = reset()


def artwork_material(name, filename, metallic, roughness):
    mat = material(name, (1, 1, 1), metallic, roughness)
    nodes = mat.node_tree.nodes
    shader = nodes.get('Principled BSDF')
    shader.inputs['Coat Weight'].default_value = 0
    shader.inputs['Coat Roughness'].default_value = 1
    shader.inputs['Specular IOR Level'].default_value = 0
    image = nodes.new('ShaderNodeTexImage')
    image.image = bpy.data.images.load(os.path.join(ASSETS, filename))
    image.image.pack()
    mat.node_tree.links.new(image.outputs['Color'], shader.inputs['Base Color'])
    mat.node_tree.links.new(image.outputs['Color'], shader.inputs['Emission Color'])
    shader.inputs['Emission Strength'].default_value = .16
    return mat


shell_material = artwork_material('Original TaC9 graphite shell', 'TaC9_Emblem_Background.png', 0, .95)
face_material = artwork_material('Original TaC9 curved artwork', 'TaC9_Emblem.png', 0, .95)
bpy.ops.mesh.primitive_uv_sphere_add(segments=128, ring_count=80, radius=2)
shell = bpy.context.object
shell.name = 'TaC9 globe shell'
shell.data.materials.append(shell_material)
for polygon in shell.data.polygons:
    polygon.use_smooth = True


def curved_face(back=False):
    rings, segments, radius = 40, 160, 1.87
    vertices = [(0, -2.012, 0)]
    uvs = [(.5, .5)]
    faces = []
    for ring in range(1, rings + 1):
        radial = radius * ring / rings
        y = -math.sqrt(4 - radial * radial) - .012
        for segment in range(segments):
            angle = math.tau * segment / segments
            x, z = radial * math.cos(angle), radial * math.sin(angle)
            vertices.append((x, y, z))
            uvs.append((.5 + x / (radius * 2), .5 + z / (radius * 2)))
    for segment in range(segments):
        faces.append((0, 1 + segment, 1 + (segment + 1) % segments))
    for ring in range(rings - 1):
        inner, outer = 1 + ring * segments, 1 + (ring + 1) * segments
        for segment in range(segments):
            nxt = (segment + 1) % segments
            faces.append((inner + segment, outer + segment, outer + nxt, inner + nxt))
    mesh = bpy.data.meshes.new('Spherical artwork cap')
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    uv_layer = mesh.uv_layers.new(name='Original artwork UV')
    for polygon in mesh.polygons:
        polygon.use_smooth = True
        for loop_index in polygon.loop_indices:
            uv_layer.data[loop_index].uv = uvs[mesh.loops[loop_index].vertex_index]
    obj = bpy.data.objects.new('Back curved logo' if back else 'Front curved logo', mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(face_material)
    if back:
        obj.rotation_euler.z = math.pi
    return obj


curved_face()
curved_face(True)
edge_y = math.sqrt(4 - 1.87 ** 2) + .013
for sign in (-1, 1):
    torus('Satin gold logo surround', (0, sign * edge_y, 0), 1.875, .014, gold)


def arc_halo_material(name, color, opacity):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.clear()
    output = nodes.new('ShaderNodeOutputMaterial')
    mix = nodes.new('ShaderNodeMixShader')
    transparent = nodes.new('ShaderNodeBsdfTransparent')
    emission = nodes.new('ShaderNodeEmission')
    emission.inputs['Color'].default_value = (*color, 1)
    emission.inputs['Strength'].default_value = 2.5
    facing = nodes.new('ShaderNodeLayerWeight')
    invert = nodes.new('ShaderNodeMath')
    invert.operation = 'SUBTRACT'
    invert.inputs[0].default_value = 1
    power = nodes.new('ShaderNodeMath')
    power.operation = 'POWER'
    power.inputs[1].default_value = 1.6
    strength = nodes.new('ShaderNodeMath')
    strength.operation = 'MULTIPLY'
    strength.inputs[1].default_value = opacity
    links = mat.node_tree.links
    links.new(facing.outputs['Facing'], invert.inputs[1])
    links.new(invert.outputs[0], power.inputs[0])
    links.new(power.outputs[0], strength.inputs[0])
    links.new(strength.outputs[0], mix.inputs[0])
    links.new(transparent.outputs[0], mix.inputs[1])
    links.new(emission.outputs[0], mix.inputs[2])
    links.new(mix.outputs[0], output.inputs['Surface'])
    return mat


def energy_curve(name, paths, thickness, mat, phase, tier, color_name):
    curve = bpy.data.curves.new(name, 'CURVE')
    curve.dimensions = '3D'
    curve.bevel_depth = thickness
    curve.bevel_resolution = 3
    curve.resolution_u = 2
    for points, width in paths:
        spline = curve.splines.new('POLY')
        spline.points.add(len(points) - 1)
        for i, (point, position) in enumerate(zip(spline.points, points)):
            point.co = (*position, 1)
            point.radius = width * (.06 + .94 * math.sin(math.pi * i / (len(points) - 1)) ** .38)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    curve.materials.append(mat)
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target='MESH')
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    obj['tac9EnergyTier'] = tier
    obj['tac9EnergyColor'] = color_name
    obj['tac9ArcPhase'] = phase
    obj.select_set(False)
    return obj


# Stable, tapered 3D discharge paths hug the existing front/back emblem surrounds.
# Separate core and halo geometry survives GLB export without screen-sized bloom passes.
energy_colors = {'gold': (1, .62, .15), 'blue': (.055, .44, 1)}
energy_materials = {}
for color_name, color in energy_colors.items():
    core_color = tuple(.55 + value * .45 for value in color)
    energy_materials[color_name] = (
        material('Energy core ' + color_name, core_color, .05, .28, 4.5),
        arc_halo_material('Energy halo ' + color_name, color, .21),
        arc_halo_material('Energy aura ' + color_name, color, .055))
for side, sign in enumerate((-1, 1)):
    for arc in range(3):
        phase = arc * 2.1 + side * .8
        start = arc * math.tau / 3 + side * .32
        def arc_point(t, branch=0):
            angle = start + t * 1.78
            jag = .012 * math.sin(t * 73 + phase) + .006 * math.sin(t * 171 + phase)
            radial = 1.9 + .018 * math.sin(t * 19 + phase) + jag + branch
            return (radial * math.cos(angle), sign * (edge_y + .012 + .028 * math.sin(t * 15 + phase)), radial * math.sin(angle))
        paths = [([arc_point(i / 96) for i in range(97)], 1)]
        for branch in range(2):
            start_t = .29 + branch * .38
            points = []
            for i in range(24):
                progress = i / 23
                points.append(arc_point(start_t + progress * .20, progress * (.13 if branch == 0 else -.105)))
            paths.append((points, .46))
        color_name = 'blue' if arc == (1 if side == 0 else 2) else 'gold'
        for tier, thickness, mat in zip(('core', 'halo', 'aura'), (.013, .05, .10), energy_materials[color_name]):
            energy_curve('TaC9 energy %s %d %d' % (tier, side, arc), paths, thickness, mat, phase, tier, color_name)

# This separate, camera-facing corona stays outside the silhouette as the globe turns.
# Front/back logo arcs alone disappear behind the sphere at side-on rotations.
for arc in range(3):
    phase = arc * 2.2
    start = arc * math.tau / 3
    rng = random.Random(912 + arc)
    jagged = [0.0] * 257
    stride, amplitude = 256, .15
    while stride > 1:
        half = stride // 2
        for j in range(0, 256, stride):
            jagged[j + half] = (jagged[j] + jagged[j + stride]) * .5 + rng.uniform(-amplitude, amplitude)
        stride = half
        amplitude *= .53
    def outer_point(t, branch=0):
        angle = start + t * 1.99
        index = min(255, int(t * 256))
        noise = jagged[index] + (jagged[index + 1] - jagged[index]) * (t * 256 - index)
        radial = 2.17 + noise + branch
        return (radial * math.cos(angle), -.12, radial * math.sin(angle))
    paths = [([outer_point(i / 112) for i in range(113)], 1)]
    for branch in range(2):
        paths.append(([outer_point(.24 + branch * .42 + i / 25 * .15, i / 25 * .11) for i in range(26)], .45))
    color_name = 'blue' if arc == 1 else 'gold'
    for tier, thickness, mat in zip(('core', 'halo', 'aura'), (.027, .078, .15), energy_materials[color_name]):
        obj = energy_curve('TaC9 outer corona %s %d' % (tier, arc), paths, thickness, mat, phase, tier, color_name)
        obj['tac9EnergyOuter'] = True

# A single animation rig keeps both logos and the physical sphere together.
objects = list(bpy.context.scene.objects)
rig = bpy.data.objects.new('TaC9 Globe Rotation', None)
bpy.context.collection.objects.link(rig)
for obj in objects:
    if not obj.get('tac9EnergyOuter'):
        obj.parent = rig
rig.rotation_euler = (0, 0, 0)
rig.keyframe_insert(data_path='rotation_euler', frame=1)
rig.rotation_euler.z = -math.tau
rig.keyframe_insert(data_path='rotation_euler', frame=241)
for layer in rig.animation_data.action.layers:
    for strip in layer.strips:
        for bag in strip.channelbags:
            for curve in bag.fcurves:
                for keyframe in curve.keyframe_points:
                    keyframe.interpolation = 'LINEAR'
scene.frame_start = 1
scene.frame_end = 240
scene.render.fps = 24
scene.frame_set(1)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(filepath=os.path.join(ASSETS, 'tac9-globe.glb'), export_format='GLB',
                          use_selection=True, export_apply=True, export_extras=True, export_cameras=False, export_lights=False)
cube('Floor', (0, 0, -2.2), (200, 200, .1), floor, 0)
studio()
camera((.2, -11.8, .65), (0, 0, -.05), 48)
render(scene, 'splash-poster', 1600, 900)

if '--globe-only' in sys.argv:
    print('TaC9 globe and electrical surrounds complete.', flush=True)
    sys.exit(0)

# A custom TaC9 GPU concept, used as illustration rather than a product photograph.
scene = reset()
cube('GPU aluminum frame', (0, 0, 0), (5.3, .82, 2.05), silver, .16)
cube('Dark front shroud', (0, -.46, 0), (5.10, .17, 1.88), black, .12)
for i in range(31):
    cube('Heat sink fin', (-2.2+i*.145, .12, .98), (.04, .8, .27), silver, .008)
cube('Center spine', (0, -.61, 0), (.46, .14, 1.88), silver, .06)
for center in (-1.31, 1.31):
    cylinder('Fan recess', (center, -.58, 0), .865, .025, rubber)
    torus('Machined fan lip', (center, -.63, 0), .86, .028, silver)
    for i in range(11):
        angle = i*math.tau/11
        points = [(.22, -.1), (.72, -.16), (.80, .02), (.36, .20)]
        verts = []
        for depth in (-.67, -.73):
            for x, z in points:
                verts.append((center+x*math.cos(angle)-z*math.sin(angle), depth,
                              x*math.sin(angle)+z*math.cos(angle)))
        mesh = bpy.data.meshes.new('Blade')
        mesh.from_pydata(verts, [], [(0,1,2,3),(4,7,6,5),(0,4,5,1),(1,5,6,2),(2,6,7,3),(3,7,4,0)])
        obj = bpy.data.objects.new('Curved rotor blade', mesh)
        bpy.context.collection.objects.link(obj)
        obj.data.materials.append(rubber)
        mod = obj.modifiers.new('Blade bevel', 'BEVEL'); mod.width=.035; mod.segments=3
        obj.modifiers.new('Blade normals', 'WEIGHTED_NORMAL')
    cylinder('Rotor center', (center, -.77, 0), .24, .09, black)
    torus('Hub accent', (center, -.823, 0), .19, .012, gold)
    text('Rotor monogram', '9', (center, -.835, 0), .29, chrome, .002)
cube('Top blue light pipe', (-1.3, -.57, .87), (1.75, .055, .035), cyan, .015)
cube('Top gold light pipe', (1.3, -.57, .87), (1.75, .055, .035), amber, .015)
for i in range(24):
    cube('PCIe contact', (-1.6+i*.115, .19, -1.12), (.07, .13, .27), gold, .008)
cube('IO bracket', (-2.70, .02, 0), (.11, 1, 2.24), black, .015)
cube('Floor', (0, 0, -1.46), (200, 200, .1), floor, 0)
studio()
camera((5.3, -10.7, 4.6), (0, 0, -.10), 52)
render(scene, 'gpu-studio', 1600, 760)

print('TaC9 Blender test assets complete.', flush=True)
