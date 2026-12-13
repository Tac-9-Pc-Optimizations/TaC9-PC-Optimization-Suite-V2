"""Cycles material for the Christmas ornament's enameled metal body."""

def finish_shell(material, coordinate_object=None, *, fine_turning=False):
    """Rebuild the shell finish. The ornament has unit radius and Z-up coordinates.

    Supply an Empty at its centre for a common object-space frame. With no Empty
    the material normalizes the mesh's generated coordinates to [-1, 1].
    The gold rails, lettering, crown and appliqué use their own materials.
    """
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()

    def node(kind, label):
        item = nodes.new(kind)
        item.label = label
        return item

    def set_input(socket, value):
        if hasattr(value, "is_output"):
            links.new(value, socket)
        else:
            socket.default_value = value

    def scalar(operation, left, right=None, label=""):
        item = node("ShaderNodeMath", label)
        item.operation = operation
        set_input(item.inputs[0], left)
        if right is not None:
            set_input(item.inputs[1], right)
        return item.outputs[0]

    def remap(value, start, end, low=0.0, high=1.0, label=""):
        item = node("ShaderNodeMapRange", label)
        item.interpolation_type = "SMOOTHSTEP"
        item.clamp = True
        for key, val in (("Value", value), ("From Min", start), ("From Max", end),
                         ("To Min", low), ("To Max", high)):
            set_input(item.inputs[key], val)
        return item.outputs[0]

    def blend(factor, dark, light, label):
        item = node("ShaderNodeMixRGB", label)
        set_input(item.inputs[0], factor)
        set_input(item.inputs[1], dark)
        set_input(item.inputs[2], light)
        return item.outputs[0]

    def linear_color(rgb):
        def to_linear(channel):
            channel /= 255.0
            return channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4
        return tuple(to_linear(int(rgb[i:i + 2], 16)) for i in (0, 2, 4)) + (1.0,)

    def noise(coords, scale, detail, label):
        item = node("ShaderNodeTexNoise", label)
        set_input(item.inputs["Vector"], coords)
        item.inputs["Scale"].default_value = scale
        item.inputs["Detail"].default_value = detail
        item.inputs["Roughness"].default_value = 0.48
        return item.outputs["Fac"]

    def bump(height, strength, distance, label):
        item = node("ShaderNodeBump", label)
        set_input(item.inputs["Height"], height)
        item.inputs["Strength"].default_value = strength
        item.inputs["Distance"].default_value = distance
        return item.outputs["Normal"]

    def scaled(value, amount):
        return scalar("MULTIPLY", value, amount)

    def add(a, b):
        return scalar("ADD", a, b)

    tex = node("ShaderNodeTexCoord", "Ornament space")
    if coordinate_object is not None:
        tex.object = coordinate_object
        coord = tex.outputs["Object"]
    else:
        norm = node("ShaderNodeVectorMath", "Unit sphere, centred on origin")
        norm.operation = "MULTIPLY_ADD"
        set_input(norm.inputs[0], tex.outputs["Generated"])
        norm.inputs[1].default_value = (2.0, 2.0, 2.0)
        norm.inputs[2].default_value = (-1.0, -1.0, -1.0)
        coord = norm.outputs[0]

    xyz = node("ShaderNodeSeparateXYZ", "Ornament axes")
    set_input(xyz.inputs[0], coord)
    x, y, z = xyz.outputs["X"], xyz.outputs["Y"], xyz.outputs["Z"]
    az = scalar("ARCTAN2", y, x, "Longitude")
    latitude_height = scalar("ABSOLUTE", z, label="Distance from equator")
    caps = remap(latitude_height, 0.565, 0.583, label="Ruby enamel above and below the brass rails")
    pole_fade = remap(latitude_height, 0.946, 0.997, 1.0, 0.0, "Feather engraving into the crown")
    pooling = noise(coord, 3.3, 2.0, "Colour pooled in fired enamel")

    # Fourteen rounded flutes radiate from each pole. A scallop cut repeats
    # across them; the smooth crest transitions catch the rectangular studio lights.
    crest = scalar("COSINE", add(scaled(az, 14.0), scaled(latitude_height, 0.8)), label="Flute arc")
    flute = scalar("POWER", add(scaled(crest, 0.5), 0.5), 2.15, "Broad fluted ruby lobes")
    arc_phase = add(scaled(latitude_height, 24.0), scaled(crest, 1.1))
    arc_dist = scalar("ABSOLUTE", scalar("SINE", arc_phase), label="Distance to scallop")
    cut = remap(arc_dist, 0.04, 0.29, 1.0, 0.0, "Engraved double-curved scallops")
    cap_depth = scalar("MULTIPLY", pole_fade, scalar("SUBTRACT", scaled(flute, 0.95), scaled(cut, 0.46)))
    cap_tone = add(add(0.18, scaled(pooling, 0.37)), scaled(flute, 0.40))
    ruby = blend(cap_tone, linear_color("590923"), linear_color("d9324e"), "Pomegranate to ruby enamel")
    ruby = blend(scaled(cut, 0.38), ruby, linear_color("481224"), "Deep ruby in the cut")

    # Two opposing families of sweeping lines form the engine-turned ground
    # under the green glaze. Keep the middle quiet enough for the long wordmark.
    sweep = add(scaled(z, 23.0), scaled(scalar("SINE", scaled(z, 9.0)), 0.63))
    fan = scaled(az, 18.0)
    hatch_a = scalar("COSINE", add(fan, sweep))
    hatch_b = scalar("COSINE", scalar("SUBTRACT", fan, sweep))
    ridge = remap(scalar("MAXIMUM", hatch_a, hatch_b), 0.77, 0.997, label="Guilloché crossing")
    shoulders = remap(latitude_height, 0.10, 0.48, 0.56, 1.0, "Deeper tooling at the band edges")
    lattice = scalar("MULTIPLY", ridge, shoulders)
    band_depth = scalar("SUBTRACT", scaled(pooling, 0.15), scaled(lattice, 0.48))
    fir_tone = add(scaled(pooling, 0.62), 0.22)
    fir = blend(fir_tone, linear_color("07372c"), linear_color("207755"), "Evergreen lacquer")
    fir = blend(scaled(lattice, 0.41), fir, linear_color("052c25"), "Glaze gathered in guilloché")
    if fine_turning:
        # Narrow chasing inside the wide lattice facets catches light through
        # the green enamel. It winds around the globe without a UV seam.
        trace = add(scaled(az, 122.0), scaled(scalar("SINE", add(scaled(z, 28.0), scaled(az, 6.0))), 3.1))
        chase = remap(scalar("COSINE", trace), .18, .94, label="Fine curved engine turning")
        facet = scalar("SUBTRACT", 1.0, scaled(lattice, .84))
        stroke = scalar("MULTIPLY", chase, facet)
        fir = blend(scaled(stroke, .32), fir, linear_color("448c6a"), "Green glaze over cut silver lines")
        band_depth = add(band_depth, scaled(stroke, .048))
        # Follow the stamped outer lobes with fine concentric cuts under the
        # ruby glaze, leaving the raised gold appliqué as the brightest metal.
        ruby_trace = add(scaled(z, 193.0), scaled(crest, 3.4))
        ruby_cut = remap(scalar("COSINE", ruby_trace), .18, .94, label="Engraved ruby flutes")
        ruby = blend(scaled(ruby_cut, .11), ruby, linear_color("f05367"), "Translucent ruby chasing")
        cap_depth = add(cap_depth, scaled(ruby_cut, .028))
    paint = blend(caps, fir, ruby, "Two fired enamel zones")

    relief = add(band_depth, scalar("MULTIPLY", caps, scalar("SUBTRACT", cap_depth, band_depth)))
    tooled_normal = bump(relief, 0.79, 0.025, "Pressed metal tool marks")
    ripple = noise(coord, 8.5, 1.35, "Soft waviness of the outer lacquer")
    coat_normal = bump(ripple, 0.21, 0.0065, "Uneven polished clear surface")
    fine = noise(coord, 113.0, 1.0, "Microscopic roughness only")
    roughness = add(add(0.175, scaled(fine, 0.058)), scaled(lattice, 0.018))
    coat_roughness = add(0.093, scaled(ripple, 0.078))

    finish = node("ShaderNodeBsdfPrincipled", "Enamel laid over turned metal")
    set_input(finish.inputs["Base Color"], paint)
    set_input(finish.inputs["Normal"], tooled_normal)
    set_input(finish.inputs["Roughness"], roughness)
    finish.inputs["Metallic"].default_value = 0.44
    finish.inputs["IOR"].default_value = 1.51
    finish.inputs["Coat Weight"].default_value = 0.78
    finish.inputs["Coat IOR"].default_value = 1.48
    set_input(finish.inputs["Coat Normal"], coat_normal)
    set_input(finish.inputs["Coat Roughness"], coat_roughness)
    out = node("ShaderNodeOutputMaterial", "Ornament surface")
    set_input(out.inputs["Surface"], finish.outputs["BSDF"])

    # Arrange the editable node graph by dependency, with human-readable labels.
    depths = {}
    def place(item, level):
        if depths.get(item.name, -1) >= level:
            return
        depths[item.name] = level
        for socket in item.inputs:
            for link in socket.links:
                place(link.from_node, level + 1)
    place(out, 0)
    rows = {}
    for item in nodes:
        depth = depths.get(item.name, 0)
        row = rows.get(depth, 0)
        item.location = (-depth * 210, -row * 250)
        rows[depth] = row + 1
    nodes.active = finish
    return material
