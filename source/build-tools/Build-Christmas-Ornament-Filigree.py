"""Build the raised metal inlay for the Christmas ornament. Run with Blender in background mode."""
import math
from pathlib import Path

import bpy
from mathutils import Vector


PROJECT = Path(__file__).resolve().parents[1]
STUDIO = PROJECT / "src" / "christmas-studio"
TAU = math.tau
bpy.ops.wm.read_factory_settings(use_empty=True)


def finish(name, rgb, metallic, roughness):
    material = bpy.data.materials.new(name)
    material.diffuse_color = (*rgb, 1)
    material.use_nodes = True
    bsdf = material.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return material


gold = finish("Engraved champagne gold", (0.78, 0.44, 0.13), 0.90, 0.25)
pale = finish("Bright-cut pale gold", (0.91, 0.77, 0.50), 0.91, 0.20)
red = finish("Rose-cut garnet", (0.29, 0.012, 0.035), 0.57, 0.17)


class Inlay:
    """Batch every detail of one finish into a single draw call."""
    def __init__(self, material):
        self.material = material
        self.vertices = []
        self.faces = []

    def wire(self, points, width, closed=False, sides=5):
        # Every section uses the surface normal to keep its bevel seated on the lacquer.
        offset = len(self.vertices)
        count = len(points)
        for i, point in enumerate(points):
            previous = points[(i-1) % count] if closed or i else point
            following = points[(i+1) % count] if closed or i+1 < count else point
            tangent = (following-previous).normalized()
            across = point.cross(tangent).normalized()
            raised = tangent.cross(across).normalized()
            for side in range(sides):
                angle = side * TAU / sides
                self.vertices.append(point + width*(math.cos(angle)*raised + math.sin(angle)*across))
        for i in range(count if closed else count-1):
            a, b = offset+sides*i, offset+sides*((i+1) % count)
            for side in range(sides):
                n = (side+1) % sides
                self.faces.append((a+side, b+side, b+n, a+n))
        if not closed:
            self.faces.append(tuple(offset+j for j in reversed(range(sides))))
            self.faces.append(tuple(offset+sides*(count-1)+j for j in range(sides)))

    def output(self):
        mesh = bpy.data.meshes.new(self.material.name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        obj = bpy.data.objects.new(mesh.name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.data.materials.append(self.material)
        return obj


base, bright, gems = (Inlay(mat) for mat in (gold, pale, red))


def sphere(lon, lat, radius=1.005):
    return Vector((math.sin(lon)*math.cos(lat), -math.cos(lon)*math.cos(lat), math.sin(lat))) * radius


def rose_cut(center, east, north, size):
    # Two staggered polygon rings let each little jewel catch a different light.
    offset = len(gems.vertices)
    normal = center.normalized()
    for depth, radius, twist in [(0, size, 0), (.005, size*.75, math.pi/8), (.009, size*.31, 0)]:
        for k in range(8):
            a = k*TAU/8+twist
            gems.vertices.append(center+depth*normal+radius*(east*math.cos(a)+north*math.sin(a)))
    for row in range(2):
        for k in range(8):
            a = offset+row*8+k
            b = offset+row*8+(k+1)%8
            gems.faces.extend([(a,b,b+8),(a,b+8,a+8)])
    gems.faces.append(tuple(offset+16+i for i in range(8)))


def snow_crystal(lon, lat, size):
    center = sphere(lon,lat,1)
    east = Vector((math.cos(lon),math.sin(lon),0))
    north = center.cross(east).normalized()

    def on_cap(x, y, radius=1.008):
        return (center+x*east+y*north).normalized()*radius

    for ray in range(6):
        a = math.pi/2 + ray*TAU/6
        dx,dy = math.cos(a), math.sin(a)
        def p(distance, side=0):
            return on_cap(size*(distance*dx-side*dy), size*(distance*dy+side*dx))
        base.wire([p(.1),p(.57),p(1)], .0027)
        for direction in (-1,1):
            bright.wire([p(.49),p(.73,direction*.19)], .0018)
            base.wire([p(.69),p(.85,direction*.13)], .00145)
    # Smooth rim of the miniature bezel, then a separate low, faceted stone.
    base.wire([on_cap(size*.18*math.cos(i*TAU/24),size*.18*math.sin(i*TAU/24),1.011)
               for i in range(24)],.0024,closed=True)
    rose_cut(center*1.01,east,north,size*.168)


for sign in (-1,1):
    for motif in range(10):
        lon = motif*TAU/10
        snow_crystal(lon, sign*math.asin(.76), .09 if motif%2 == 0 else .058)
    # Two fine braided wires wind around the cap and have actual over/under relief.
    for strand, batch in [(0,base),(math.pi,bright)]:
        points=[]
        for i in range(1080):
            a = TAU*i/1080
            wave = 36*a+strand
            points.append(sphere(a,sign*(math.asin(.632)+.014*math.sin(wave)),1.008+.0028*math.cos(wave)))
        batch.wire(points,.0022,closed=True)

for batch in (base,bright,gems):
    batch.output()
bpy.ops.wm.save_as_mainfile(filepath=str(STUDIO / "ornament-filigree.blend"))
bpy.ops.export_scene.gltf(filepath=str(STUDIO / "ornament-filigree.glb"), export_format='GLB',
                          export_yup=True, export_texcoords=False, export_cameras=False, export_lights=False)
