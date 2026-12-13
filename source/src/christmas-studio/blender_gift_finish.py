"""Cycles finishes for the three Christmas gift meshes and their registered inks.

Run upgrade_gift_materials() immediately after the glTF import. Its UV images,
vertex pigment, and all scene transforms remain the source of truth.
"""

import re

import bpy


class Finish:
    def __init__(self, material):
        material.use_nodes = True
        self.tree = material.node_tree
        self.link = self.tree.links.new
        self.surface = next(n for n in self.tree.nodes if n.type == 'BSDF_PRINCIPLED')
        self.output = next(n for n in self.tree.nodes if n.type == 'OUTPUT_MATERIAL')
        self.uv = self.new('ShaderNodeTexCoord', 'Existing wrap registration', -1320, -50).outputs['UV']
        self.source = self.surface.inputs['Base Color']
        self.foil = self.surface.inputs['Metallic']
        self.pigment = self.source.links[0].from_socket if self.source.links else None
        self.pigment_color = tuple(self.source.default_value)
        self.foil_mask = self.foil.links[0].from_socket if self.foil.links else None
        self.surface.label = 'Body finish'
        self.surface.location = (60, 450)
        self.output.location = (750, 450)
        for name in ('Alpha', 'Metallic', 'Roughness', 'Normal', 'Coat Weight',
                     'Sheen Weight', 'Transmission Weight', 'Anisotropic'):
            self.unlink(self.surface.inputs[name])
        self.surface.inputs['Alpha'].default_value = 1

    def new(self, kind, label, x, y):
        node = self.tree.nodes.new(kind)
        node.label = label
        node.location = x, y
        return node

    def unlink(self, socket):
        for connection in list(socket.links):
            self.tree.links.remove(connection)

    def scale(self, coordinates, scale, label, x, y):
        node = self.new('ShaderNodeVectorMath', label, x, y)
        node.operation = 'MULTIPLY'
        node.inputs[1].default_value = scale
        self.link(coordinates, node.inputs[0])
        return node.outputs['Vector']

    def noise(self, coords, frequency, detail, label, x, y):
        node = self.new('ShaderNodeTexNoise', label, x, y)
        node.inputs['Scale'].default_value = frequency
        node.inputs['Detail'].default_value = detail
        self.link(coords, node.inputs['Vector'])
        return node.outputs['Fac']

    def remap(self, val, low, high, label, x, y, domain=(0, 1)):
        node = self.new('ShaderNodeMapRange', label, x, y)
        node.inputs['From Min'].default_value, node.inputs['From Max'].default_value = domain
        node.inputs['To Min'].default_value, node.inputs['To Max'].default_value = low, high
        self.link(val, node.inputs['Value'])
        return node.outputs['Result']

    def bump(self, height, distance, strength, label, x, y, normal=None):
        node = self.new('ShaderNodeBump', label, x, y)
        node.inputs['Strength'].default_value = strength
        node.inputs['Distance'].default_value = distance
        self.link(height, node.inputs['Height'])
        if normal is not None:
            self.link(normal, node.inputs['Normal'])
        return node.outputs['Normal']

    def mix(self, first, second, amount, label, x, y):
        blend = self.new('ShaderNodeMixShader', label, x, y)
        if isinstance(amount, (int, float)):
            blend.inputs[0].default_value = amount
        else:
            self.link(amount, blend.inputs[0])
        self.link(first, blend.inputs[1])
        self.link(second, blend.inputs[2])
        return blend.outputs[0]

    def pigment_on(self, socket):
        if self.pigment is None:
            socket.default_value = self.pigment_color
        else:
            self.link(self.pigment, socket)


def _paper(g, variant, role):
    p = g.surface
    paper = role.startswith('Paper')
    stock = role in ('Bed', 'Liner')
    p.inputs['Metallic'].default_value = 0
    p.inputs['IOR'].default_value = 1.45
    p.inputs['Specular IOR Level'].default_value = .38 if paper else .28
    p.inputs['Coat Weight'].default_value = .15 if paper else .018
    p.inputs['Coat Roughness'].default_value = .37 if paper else .6
    # Long and short wood fibres read on the creases of the physical folded paper.
    strand = g.scale(g.uv, (38, 236, 1), 'Fibre direction', -1090, -180)
    grain = g.noise(strand, 1.13, 1.6, 'Paper grain', -890, -180)
    surface = g.noise(g.uv, 13.6, 2.5, 'Pressure of the calender', -890, 95)
    roughness = g.remap(surface, .62 if stock else .41, .91 if stock else .65,
                        'Matte rag stock' if stock else 'Polished print', -540, 95)
    g.link(roughness, p.inputs['Roughness'])
    base_relief = g.bump(grain, .00050 if stock else .00030, .26 if stock else .17,
                         'Compressed fibres', -490, -180)
    g.link(base_relief, p.inputs['Normal'])

    if not paper or g.foil_mask is None:
        return p.outputs[0]
    # The blue channel of the same packed GLB map traces the actual die; the
    # fine unprinted paper is effectively dielectric and cannot gleam like gold.
    foil_mask = g.remap(g.foil_mask, 0, 1, 'Registered stamping die', -490, 700, (.045, .48))
    foil = g.new('ShaderNodeBsdfPrincipled', 'Hot-stamped relief foil', 50, 90)
    colors = {'Claret': (.66, .373, .098, 1), 'Fir': (.46, .45, .205, 1),
              'Tartan': (.59, .34, .092, 1)}
    foil.inputs['Base Color'].default_value = colors[variant]
    foil.inputs['Metallic'].default_value = .93
    foil.inputs['Anisotropic'].default_value = .23
    foil.inputs['Coat Weight'].default_value = .10
    foil.inputs['Coat Roughness'].default_value = .2
    gloss = g.remap(surface, .17, .31, 'Foil polish', -330, 40)
    g.link(gloss, foil.inputs['Roughness'])
    impression = g.bump(foil_mask, .00024, .27, 'Foil and compressed die edge',
                        -215, 700, base_relief)
    g.link(impression, foil.inputs['Normal'])
    g.link(impression, p.inputs['Coat Normal'])
    return g.mix(p.outputs[0], foil.outputs[0], foil_mask, 'Printed stock and metallic inlay', 460, 450)


def _ribbon(g, variant, wire):
    p = g.surface
    # UV U follows the whole ribbon through the knot; V runs across the band.
    tangent = g.new('ShaderNodeTangent', 'Direction along each silk loop', -410, 355)
    tangent.direction_type = 'UV_MAP'
    g.link(tangent.outputs[0], p.inputs['Tangent'])
    p.inputs['IOR'].default_value = 1.52
    p.inputs['Metallic'].default_value = .87 if wire else (.35 if variant == 'Claret' else .055)
    p.inputs['Anisotropic'].default_value = .68 if wire else .79
    p.inputs['Anisotropic Rotation'].default_value = .0 if wire else .25
    p.inputs['Sheen Weight'].default_value = .1 if wire else (.82 if variant == 'Fir' else .59)
    p.inputs['Sheen Roughness'].default_value = .47 if variant == 'Fir' else .29
    p.inputs['Sheen Tint'].default_value = {
        'Claret': (.69, .382, .125, 1), 'Fir': (.50, .099, .128, 1),
        'Tartan': (.19, .37, .22, 1)}[variant]
    p.inputs['Coat Weight'].default_value = .10 if wire else .025
    p.inputs['Coat Roughness'].default_value = .28
    rough = g.noise(g.uv, 22, 1.2, 'Spun thread lustre', -860, 135)
    bounds = (.17, .30) if wire else ((.32, .55) if variant == 'Fir' else (.23, .395))
    g.link(g.remap(rough, *bounds, 'Thread polish', -575, 125), p.inputs['Roughness'])
    # Woven selvage and silk have different lusters, as well as different dyes.
    fibre = g.scale(g.uv, (48 if wire else 43, 182, 1), 'Parallel silk fibres', -1085, -185)
    thread = g.noise(fibre, 1.23, 1.4, 'Subpixel weave', -870, -185)
    normal = g.bump(thread, .00028, .18, 'Fine woven finish', -460, -185)
    g.link(normal, p.inputs['Normal'])
    return p.outputs[0]


def _tissue(g, index):
    p = g.surface
    p.inputs['IOR'].default_value = 1.40
    p.inputs['Metallic'].default_value = 0
    p.inputs['Roughness'].default_value = .84
    p.inputs['Specular IOR Level'].default_value = .23
    p.inputs['Sheen Weight'].default_value = .16
    p.inputs['Sheen Roughness'].default_value = .78
    # Each folded sheet is one physical ply. Use colored diffuse transmission
    # through that layer, rather than glass refraction or an opaque white face.
    fuzzy = g.scale(g.uv, (96, 176, 1), 'Short tissue fibres', -1050, -120)
    fibres = g.noise(fuzzy, 1.4, 1.4, 'Fine tissue pulp', -820, -120)
    normal = g.bump(fibres, .00031, .19, 'Tissue tooth', -490, -120)
    g.link(normal, p.inputs['Normal'])
    translucent = g.new('ShaderNodeBsdfTranslucent', 'Light through dyed tissue', 70, 190)
    g.pigment_on(translucent.inputs['Color'])
    g.link(normal, translucent.inputs['Normal'])
    clumps = g.noise(g.uv, 9.4, 2.0, 'Irregular pulp density', -820, 110)
    light = g.remap(clumps, .32, .54, 'Diffuse transmission', -505, 110)
    body = g.mix(p.outputs[0], translucent.outputs[0], light, 'Single dyed ply', 320, 380)
    transparency = g.new('ShaderNodeBsdfTransparent', 'Air between fibres', 190, 20)
    return g.mix(body, transparency.outputs[0], .09 if index % 2 else .16, 'Thin gossamer', 525, 335)


def upgrade_gift_materials(materials=None):
    """Return the material names actually bound to Cycles finishes. Safe to call twice."""
    result = []
    for material in list(materials if materials is not None else bpy.data.materials):
        name = material.name
        found = re.match(r'^Gift_(Claret|Fir|Tartan)_(PaperPrint|PaperFace|PaperSeam|Satin|Selvage|Liner|TurnIn|Bed|Tissue[0-6])(?:\.\d+)?$', name)
        if not found:
            continue
        result.append(name)
        if material.get('tac9_cycles_gift_finish'):
            continue
        variant, role = found.groups()
        graph = Finish(material)
        if role.startswith('Tissue'):
            finished = _tissue(graph, int(role[-1]))
        elif role in ('Satin', 'Selvage'):
            finished = _ribbon(graph, variant, role == 'Selvage')
        else:
            finished = _paper(graph, variant, role)
        graph.link(finished, graph.output.inputs['Surface'])
        material['tac9_cycles_gift_finish'] = 1
    return result
