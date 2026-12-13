"""Hand-pulled peppermint enamel and brass piping for the Christmas medallion.

Assign finish_letters to the front faces. Give the bevel and extrusion their
own material slot and call finish_letter_bevel on it. Geometry makes the lip
and its silhouette; the grain and stripe in this shader are surface detail.
"""

import math


def _material_graph(material):
    material.use_nodes = True
    tree = material.node_tree
    tree.nodes.clear()

    def node(kind, label, x, y):
        item = tree.nodes.new(kind)
        item.label = label
        item.location = (x, y)
        return item

    return node, tree.links.new


def finish_letters(material, lower=False, coordinate_object=None, *,
                   period=0.27, plane="XZ", phase=None):
    """Set the candy face finish and return material.

    period is the stripe spacing along X in reference-space units. Start with
    approximately 5–6 periods per whole word. For separately transformed
    letters use ONE scale-1 Empty shared by both rows, parented to the plaque
    and aligned with the lettering plane. Otherwise coordinates are world-space.
    """
    plane = plane.upper()
    if plane not in ("XY", "XZ") or not math.isfinite(period) or period <= 0:
        raise ValueError("Use XY or XZ and a positive finite stripe period")
    if phase is None:
        phase = 0.16 if lower else 0.0
    node, link = _material_graph(material)
    if coordinate_object is None:
        coordinates = node("ShaderNodeNewGeometry", "Shared world coordinates", -1160, 150)
        location = coordinates.outputs["Position"]
    else:
        coordinates = node("ShaderNodeTexCoord", "Registered to the moving plaque", -1160, 150)
        coordinates.object = coordinate_object
        location = coordinates.outputs["Object"]

    project = node("ShaderNodeVectorMath", "Oblique ribbon across the word", -940, 300)
    project.operation = "DOT_PRODUCT"
    incline = -0.57 / period
    project.inputs[1].default_value = (
        1.0 / period, incline if plane == "XY" else 0, incline if plane == "XZ" else 0
    )
    link(location, project.inputs[0])

    flow = node("ShaderNodeTexNoise", "Variation in the drawn ribbon", -940, 60)
    flow.inputs["Scale"].default_value = 0.67 / period
    flow.inputs["Detail"].default_value = 2
    link(location, flow.inputs["Vector"])
    bend = node("ShaderNodeMath", "Slight hand-pulled curvature", -715, 50)
    bend.operation = "MULTIPLY_ADD"
    bend.inputs[1].default_value = 0.068
    bend.inputs[2].default_value = phase - 0.034
    link(flow.outputs["Fac"], bend.inputs[0])
    stripe = node("ShaderNodeMath", "Ribbon registration", -495, 300)
    stripe.operation = "ADD"
    link(project.outputs["Value"], stripe.inputs[0])
    link(bend.outputs[0], stripe.inputs[1])
    repeat = node("ShaderNodeMath", "Repeat without a visible seam", -290, 300)
    repeat.operation = "FRACT"
    link(stripe.outputs[0], repeat.inputs[0])

    def ramp(label, y, stops):
        item = node("ShaderNodeValToRGB", label, -60, y)
        sequence = item.color_ramp
        sequence.interpolation = "EASE"
        sequence.elements.remove(sequence.elements[1])
        for i, (at, color) in enumerate(stops):
            stop = sequence.elements.new(at) if i else sequence.elements[0]
            stop.position = at
            stop.color = (*color, 1)
        link(repeat.outputs[0], item.inputs[0])
        return item.outputs["Color"]

    # All colors are scene-linear. Airy vanilla fills and saturated red
    # pigment retain their hues below long reflected softbox highlights.
    vanilla = (0.83, 0.71, 0.55)
    red = (0.49, 0.008, 0.020)
    dark_red = (0.27, 0.003, 0.014)
    pigment = ramp("Ruby ribbon in ivory enamel", 465, [
        (0.0, vanilla), (0.077, vanilla), (0.089, dark_red),
        (0.145, red), (0.427, red), (0.464, dark_red), (0.477, vanilla),
        (0.611, vanilla), (0.618, red), (0.639, red), (0.647, vanilla),
        (1.0, vanilla)
    ])
    black, white = (0.0,) * 3, (1.0,) * 3
    gilding = ramp("Thin foil at the ribbon edge", 190, [
        (0.458, black), (0.465, white), (0.484, white), (0.491, black)
    ])
    section = ramp("Rounded candy crest and recessed foil channel", -35, [
        (at, (height,) * 3) for at, height in [
            (0.000, .13), (.052, .13), (.076, .06), (.092, .16),
            (.128, .63), (.182, .91), (.265, 1.0), (.343, .94),
            (.405, .77), (.444, .44), (.463, .08), (.476, .05),
            (.482, .07), (.505, .13), (.594, .13), (.616, .21),
            (.629, .29), (.646, .16), (.661, .13), (1.0, .13)
        ]
    ])
    raised = node("ShaderNodeBump", "Rolled red ribbon / incised gold seam", 170, -200)
    raised.inputs["Strength"].default_value = 0.88
    raised.inputs["Distance"].default_value = period * 0.026
    link(section, raised.inputs["Height"])

    cloud = node("ShaderNodeTexNoise", "Pigment below clear enamel", -590, -540)
    cloud.inputs["Scale"].default_value = 3.6 / period
    cloud.inputs["Detail"].default_value = 2.5
    cloud.inputs["Distortion"].default_value = 0.25
    link(location, cloud.inputs["Vector"])
    pearl = node("ShaderNodeValToRGB", "Soft pearl and ruby pigment variation", -300, -570)
    pearl.color_ramp.elements[0].position = 0.22
    pearl.color_ramp.elements[0].color = (0.79, 0.71, 0.68, 1)
    pearl.color_ramp.elements[1].position = 0.77
    pearl.color_ramp.elements[1].color = (1, 0.998, 0.984, 1)
    link(cloud.outputs["Fac"], pearl.inputs[0])
    depth = node("ShaderNodeMixRGB", "Tint below glaze", 175, 565)
    depth.blend_type = "MULTIPLY"
    depth.inputs[0].default_value = 0.66
    link(pigment, depth.inputs[1])
    link(pearl.outputs["Color"], depth.inputs[2])

    grain = node("ShaderNodeTexNoise", "Fine rolled enamel finish", -270, -185)
    grain.inputs["Scale"].default_value = 36 / period
    grain.inputs["Detail"].default_value = 2.0
    link(location, grain.inputs["Vector"])
    roughness = node("ShaderNodeMapRange", "Glaze roughness", -20, -120)
    roughness.inputs["To Min"].default_value = 0.17
    roughness.inputs["To Max"].default_value = 0.255
    link(grain.outputs["Fac"], roughness.inputs["Value"])
    bump = node("ShaderNodeBump", "Polished microrelief", -20, -365)
    bump.inputs["Strength"].default_value = 0.12
    bump.inputs["Distance"].default_value = period * 0.00093
    link(raised.outputs["Normal"], bump.inputs["Normal"])
    link(grain.outputs["Fac"], bump.inputs["Height"])

    enamel = node("ShaderNodeBsdfPrincipled", "Deep clear-glazed candy enamel", 245, 380)
    enamel.inputs["IOR"].default_value = 1.49
    enamel.inputs["Coat Weight"].default_value = 0.45
    enamel.inputs["Coat Roughness"].default_value = 0.105
    enamel.inputs["Subsurface Weight"].default_value = 0.065
    enamel.inputs["Subsurface Scale"].default_value = period * 0.023
    enamel.inputs["Transmission Weight"].default_value = 0.032
    link(depth.outputs["Color"], enamel.inputs["Base Color"])
    link(roughness.outputs["Result"], enamel.inputs["Roughness"])
    link(bump.outputs["Normal"], enamel.inputs["Normal"])
    link(raised.outputs["Normal"], enamel.inputs["Coat Normal"])
    foil = node("ShaderNodeBsdfPrincipled", "Burnished gold foil", 245, -80)
    foil.inputs["Base Color"].default_value = (0.80, 0.435, 0.132, 1)
    foil.inputs["Metallic"].default_value = 0.965
    foil.inputs["Roughness"].default_value = 0.23
    link(bump.outputs["Normal"], foil.inputs["Normal"])
    mix = node("ShaderNodeMixShader", "Enamel and set gold", 545, 300)
    link(gilding, mix.inputs[0])
    link(enamel.outputs["BSDF"], mix.inputs[1])
    link(foil.outputs["BSDF"], mix.inputs[2])
    output = node("ShaderNodeOutputMaterial", "Letter face", 750, 300)
    link(mix.outputs[0], output.inputs["Surface"])
    return material


def finish_letter_bevel(material):
    """Polished warm brass for a separate bevel / extrusion material slot."""
    node, link = _material_graph(material)
    metal = node("ShaderNodeBsdfPrincipled", "Raised brass perimeter", 0, 0)
    metal.inputs["Base Color"].default_value = (0.82, 0.47, 0.173, 1)
    metal.inputs["Metallic"].default_value = 0.96
    metal.inputs["Roughness"].default_value = 0.205
    metal.inputs["Coat Weight"].default_value = 0.13
    metal.inputs["Coat Roughness"].default_value = 0.16
    output = node("ShaderNodeOutputMaterial", "Letter edge", 320, 0)
    link(metal.outputs["BSDF"], output.inputs["Surface"])
    return material
