"""Blender scene component for the Christmas flight. +X is forward and Z is up."""
import math
from functools import lru_cache
from random import Random

import bpy
from mathutils import Vector


def _object(name, data, parent, pos=(0, 0, 0)):
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    obj.location = pos
    return obj


def _finish(name, color, rough=.5, metal=0, grain=0, sheen=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    tree = mat.node_tree
    surface = tree.nodes.get("Principled BSDF")
    surface.inputs["Base Color"].default_value = (*color, 1)
    surface.inputs["Metallic"].default_value = metal
    surface.inputs["Roughness"].default_value = rough
    if "Sheen Weight" in surface.inputs:
        surface.inputs["Sheen Weight"].default_value = sheen
    if grain:
        noise = tree.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = grain
        noise.inputs["Detail"].default_value = 2
        bump = tree.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = .17
        bump.inputs["Distance"].default_value = .011
        tree.links.new(noise.outputs["Fac"], bump.inputs["Height"])
        tree.links.new(bump.outputs["Normal"], surface.inputs["Normal"])
    return mat


@lru_cache(maxsize=None)
def _oval_mesh(material):
    rings, steps = 14, 24
    verts = [(0, 0, -1)]
    for i in range(1, rings):
        z = -math.cos(i*math.pi/rings)
        r = math.sin(i*math.pi/rings)
        verts.extend((r*math.cos(k*math.tau/steps), r*math.sin(k*math.tau/steps), z) for k in range(steps))
    verts.append((0, 0, 1))
    faces = [(0, 1+(i+1)%steps, 1+i) for i in range(steps)]
    for j in range(rings-2):
        for i in range(steps):
            a = 1+j*steps+i
            b = 1+j*steps+(i+1)%steps
            faces.append((a, b, b+steps, a+steps))
    top = len(verts)-1
    faces.extend((top-steps+i, top-steps+(i+1)%steps, top) for i in range(steps))
    mesh = bpy.data.meshes.new(material.name+" luster")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(material)
    for f in mesh.polygons:
        f.use_smooth = True
    return mesh


def _oval(name, pos, radius, material, parent, rot=(0, 0, 0)):
    obj = _object(name, _oval_mesh(material), parent, pos)
    obj.scale = radius
    obj.rotation_euler = rot
    return obj


def _line(name, points, radius, material, parent, cyclic=False, weights=None):
    data = bpy.data.curves.new(name, "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 8
    data.bevel_depth = radius
    data.bevel_resolution = 3
    data.use_fill_caps = True
    spline = data.splines.new("BEZIER")
    spline.bezier_points.add(len(points)-1)
    for i, (point, co) in enumerate(zip(spline.bezier_points, points)):
        point.co = co
        point.handle_left_type = point.handle_right_type = "AUTO"
        if weights:
            point.radius = weights[i]
    spline.use_cyclic_u = cyclic
    data.materials.append(material)
    return _object(name, data, parent)


def _block(name, pos, dims, material, parent, rounding):
    verts = [(x*dims[0]/2,y*dims[1]/2,z*dims[2]/2)
             for z in (-1,1) for y in (-1,1) for x in (-1,1)]
    faces = [(0,2,3,1),(4,5,7,6),(0,1,5,4),(2,6,7,3),(0,4,6,2),(1,3,7,5)]
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(material)
    obj=_object(name,mesh,parent,pos)
    bevel=obj.modifiers.new("Rounded corners","BEVEL")
    bevel.width=rounding
    bevel.segments=3
    obj.modifiers.new("Polished planes","WEIGHTED_NORMAL")
    return obj


def _cheek(parent, side, red, gold, wood, leather):
    # Raised back at the left, dipped step-through side and a rolled prow.
    outline=[(-1.1,.44),(-1.22,.85),(-1.34,1.34),(-1.13,1.49),(-.87,1.43),
             (-.65,1.12),(-.39,.94),(-.01,.83),(.23,.85),(.55,.98),(.93,1.10),
             (1.07,1.06),(1.05,.93),(.85,.72),(.69,.44),(.43,.29),(-.83,.28)]
    n=len(outline)
    ys=sorted([side*.485,side*.55])
    v=[(x,y,z) for y in ys for x,z in outline]
    faces=[tuple(range(n)),tuple(reversed(range(n,2*n)))]
    faces.extend((i,n+i,n+(i+1)%n,(i+1)%n) for i in range(n))
    mesh=bpy.data.meshes.new("Bent panel")
    mesh.from_pydata(v,[],faces)
    mesh.materials.append(red)
    obj=_object("Oxblood lacquer side",mesh,parent)
    mod=obj.modifiers.new("Carved lip","BEVEL")
    mod.width=.03
    mod.segments=3
    obj.modifiers.new("Panel normals","WEIGHTED_NORMAL")
    def scroll(name, pts, width, mat=gold, y=.572, weights=None):
        return _line(name, [(x,y*side,z) for x,z in pts],width,mat,parent,weights=weights)
    scroll("Gold leaf gunwale",outline[2:13],.036)
    scroll("Lower coachline",[(-1.09,.48),(-.88,.38),(-.55,.35),(.33,.36),(.63,.46),(.84,.75)],.016)
    scroll("Swept acanthus", [(-1.16,1.22),(-1.00,1.20),(-.86,.99),(-.60,.75),(-.18,.58),(.21,.61),(.58,.83),(.83,.93)],.023,weights=[.3,.8,1.15,1,.72,.7,.66,.15])
    scroll("Acanthus curl",[(-.68,.82),(-.88,.85),(-.92,.71),(-.83,.64),(-.75,.71)],.020,weights=[.9,1,.8,.6,.16])
    scroll("Prow curl",[(.31,.66),(.48,.66),(.54,.72),(.50,.78),(.45,.75)],.016,weights=[.8,.9,.8,.5,.12])
    for i in range(13):
        x=-.84+i*.109
        _oval("Brass rivet",(x,side*.568,.44+max(0,x)*.07),(.014,.009,.014),gold,parent)
    scroll("Steam-bent ash runner",[(-1.33,.18),(-1.18,.09),(-.78,.054),(.51,.054),(1.06,.15),(1.36,.37),(1.42,.58),(1.31,.68),(1.18,.60)], .044, wood, .43)
    scroll("Runner shoe",[(-1.26,.12),(-.91,.031),(.52,.031),(1.10,.14),(1.40,.41),(1.42,.58)], .014, gold, .43)
    for x in (-.78,.53):
        scroll("Coach spring",[(x-.20,.075),(x-.13,.19),(x+.07,.30),(x+.13,.45)],.034,gold,.43)
    scroll("Buttoned leather rail",[(-1.28,1.34),(-1.14,1.44),(-.92,1.40),(-.75,1.2)],.039,leather,.50)


def _rotation_keys(obj, pose):
    for frame in range(1,122,5):
        obj.rotation_euler=pose(math.tau*(frame-1)/120)
        obj.keyframe_insert(data_path="rotation_euler",frame=frame)


def build_rider():
    rng=Random(9473)
    root=_object("Sleigh assembly",None,None)
    root.empty_display_size=.12
    red=_finish("Claret enamel",(.235,.009,.018),.22,.35)
    gold=_finish("Hammered warm gilt",(.78,.43,.105),.23,.83,110)
    wood=_finish("Steam bent cherry",(.18,.063,.021),.27,.16,64)
    leather=_finish("Oxblood leather",(.078,.014,.012),.37,.05,78)
    coat=_finish("Cranberry wool",(.49,.014,.025),.55,0,105,.25)
    velvet=_finish("Cap crimson velvet",(.58,.023,.034),.5,0,120,.38)
    fur=_finish("Ivory fleece",(.92,.83,.66),.77,0,66,.35)
    hair=_finish("Silver white beard",(.96,.91,.80),.53,.02,72,.32)
    strand=_finish("Cream hair highlight",(1,.95,.83),.48,.02)
    skin=_finish("Warm face",(.79,.41,.27),.51,0,92)
    flush=_finish("Cheeks and nose",(.85,.34,.22),.50,0,85)
    dark=_finish("Boot leather",(.025,.017,.014),.32,.04,60)
    eye=_finish("Iris",(.026,.044,.039),.18)
    green=_finish("Forest velvet",(.022,.125,.081),.52,0,72,.32)
    sackmat=_finish("Velvet gift bag",(.31,.027,.028),.72,0,110,.3)
    for side in (-1,1):
        _cheek(root,side,red,gold,wood,leather)
    _block("Footboard",(-.07,0,.40),(1.85,.97,.18),wood,root,.07)
    _block("Seat bolster",(-.28,0,.81),(.69,.94,.20),leather,root,.082)
    _block("Seat back",(-.62,0,1.00),(.16,.91,.57),leather,root,.07).rotation_euler.y=-.22
    _oval("Gift sack",(-.91,0,1.19),(.39,.40,.49),sackmat,root,(0,-.23,-.1))
    for i in range(10):
        a=math.tau*i/10
        _line("Sack gathers",[(-.95+.27*math.cos(a),.33*math.sin(a),1.27),
                  (-1.01+.19*math.cos(a),.22*math.sin(a),1.54),(-1.05+.087*math.cos(a),.10*math.sin(a),1.63)],
                  .012,sackmat,root,weights=[.15,.8,.22])
    _oval("Satchel neck",(-1.05,0,1.65),(.13,.14,.09),sackmat,root)
    _line("Braided sack cord",[(-1.05+.11*math.cos(i*math.tau/10),.12*math.sin(i*math.tau/10),1.625) for i in range(10)],.016,gold,root,True)
    for x,y,z,sz,material in [(-.95,-.20,1.67,.24,green),(-1.00,.12,1.78,.19,red)]:
        parcel=_block("Wrapped parcel",(x,y,z),(sz,.8*sz,.83*sz),material,root,.012)
        parcel.rotation_euler.y=-.13
        _block("Gift ribbon",(0,0,0),(.13*sz,.80*sz+.003,.83*sz+.003),gold,parcel,.003)
        _block("Cross ribbon",(0,0,0),(sz+.003,.12*sz,.83*sz+.005),gold,parcel,.003)
        for side in (-1,1):
            _line("Tied ribbon loop",[(0,0,sz*.43),(-.036,side*.046,sz*.55),
                      (.005,side*.065,sz*.55),(.025,side*.02,sz*.46),(0,0,sz*.43)],.008,gold,parcel)
    rider=_object("Santa seat pivot",None,root,(-.22,0,.85))
    _rotation_keys(rider,lambda t:(.022*math.sin(t),-.045+.026*math.sin(2*t),-.03+.045*math.sin(t)))
    _oval("Fur coat body",(0,0,.37),(.32,.30,.44),coat,rider,(0,-.13,0))
    for side in (-1,1):
        _line("Tailored side seam",[(-.11,side*.221,.64),(-.13,side*.269,.50),(-.10,side*.281,.36),
                   (-.048,side*.26,.17)],.009,velvet,rider,weights=[.25,.8,.8,.2])
        _line("Gather over sash",[(.24,side*.129,.47),(.205,side*.204,.43),(.105,side*.268,.424)],
              .012,velvet,rider,weights=[.16,.9,.12])
    _line("Sheepskin placket",[(.131,0,.703),(.248,0,.592),(.309,0,.479),(.324,0,.362)],.023,fur,rider,
          weights=[1,.92,.86,.75])
    for x,z in [(.274,.57),(.305,.48),(.323,.389)]:
        _oval("Antique brass coat button",(x,-.049,z),(.014,.016,.016),gold,rider)
    _oval("Belt",(.012,0,.29),(.329,.308,.082),dark,rider,(0,-.09,0))
    _block("Belt buckle",(.339,0,.29),(.029,.15,.094),gold,rider,.014)
    _block("Buckle inset",(.356,0,.29),(.01,.103,.055),dark,rider,.008)
    for side in (-1,1):
        _oval("Breeches",(.26,side*.166,.088),(.32,.141,.15),coat,rider,(0,.11,0))
        _oval("Boot shaft",(.50,side*.165,-.076),(.105,.115,.204),dark,rider,(0,-.11,0))
        _oval("Boot toe",(.60,side*.165,-.223),(.196,.129,.088),dark,rider)
        _oval("Boot cuff",(.491,side*.165,.045),(.125,.134,.061),leather,rider)
    head=_object("Santa head",None,rider,(-.012,0,.77))
    _rotation_keys(head,lambda t:(.037*math.sin(2*t),.035*math.sin(2*t-.5),-.19+.15*math.sin(t-.25)))
    _oval("Face",(.016,0,.083),(.162,.155,.196),skin,head)
    for side in (-1,1):
        _oval("Ear",(-.008,side*.147,.085),(.054,.034,.071),flush,head)
        _oval("Rosy cheek",(.113,side*.083,.069),(.059,.071,.056),flush,head)
        _oval("Eye white",(.151,side*.067,.140),(.019,.032,.022),hair,head)
        _oval("Eye",(.17,side*.071,.141),(.008,.013,.015),eye,head)
        _oval("Catch light",(.177,side*.070,.146),(.003,.004,.004),strand,head)
        _line("Raised white brow",[(.129,side*.107,.174),(.151,side*.076,.186),(.158,side*.043,.174)],.016,hair,head,weights=[.2,1,.64])
        lens=[(.17+.013*math.cos(i*math.tau/12),side*.066+.040*math.cos(i*math.tau/12),.123+.032*math.sin(i*math.tau/12)) for i in range(12)]
        _line("Spectacle rim",lens,.0038,gold,head,True)
        _line("Spectacle bow",[(.165,side*.10,.129),(.099,side*.144,.134),(-.018,side*.154,.14)],.0036,gold,head)
    _line("Spectacle bridge",[(.177,-.027,.128),(.187,0,.14),(.177,.027,.128)],.0038,gold,head)
    _oval("Nose",(.175,0,.084),(.051,.053,.047),flush,head)
    _line("Beard drape",[(.123,0,.012),(.18,0,-.061),(.205,0,-.138),(.264,0,-.224),(.279,0,-.265)],
          .118,hair,head,weights=[1,1.02,.85,.54,.10])
    for i in range(46):
        a=rng.uniform(-1.5,1.5)
        height=rng.uniform(-.015,.071)
        y=.134*math.sin(a)
        x=.044+.105*math.cos(a)
        length=.16+.13*math.cos(a)+rng.uniform(-.033,.025)
        _line("Tapered beard lock",[(x,y,height),(x+.066,y+.010*math.sin(i),height-length*.26),
                  (x+.105,y*.94+.014*math.cos(i),height-length*.54),(x+.13,y*.65-.009*math.sin(i),height-length*.77),
                  (x+.143,y*.47+.008*math.cos(i),height-length)],.020,hair if i%5 else strand,head,weights=[.66,1,.82,.64,.045])
    for side in (-1,1):
        _line("Curled moustache",[(.176,side*.008,.045),(.196,side*.038,.042),(.177,side*.077,.028),
                  (.151,side*.107,.041)],.021,hair,head,weights=[.83,1,.79,.12])
    _line("Folded stocking cap",[(-.005,0,.211),(-.039,.002,.31),(-.102,.008,.37),(-.183,.007,.327),(-.222,-.006,.252)],.158,velvet,head,weights=[1,.77,.47,.26,.085])
    for i in range(24):
        a=math.tau*i/24
        _oval("Soft brim",(-.006+.157*math.cos(a),.152*math.sin(a),.219+.005*math.sin(3*a)),(.036,.035,.039+rng.uniform(0,.009)),fur,head)
        _line("Fleece staple",[(-.006+.173*math.cos(a),.169*math.sin(a),.234),(-.006+.182*math.cos(a),.174*math.sin(a),.22),
                 (-.006+.170*math.cos(a+.025),.172*math.sin(a+.025),.195+rng.uniform(-.015,.007))],.013,fur,head,weights=[.7,1,.06])
    _oval("Cap pompom",(-.224,-.006,.242),(.045,.046,.054),fur,head)
    for i in range(19):
        a=math.tau*i/19
        _oval("Coat collar",(-.015+.162*math.cos(a),.173*math.sin(a),.709+.019*math.cos(a)),(.061,.053,.05+rng.uniform(0,.022)),fur,rider)
    anchors=[]
    for side in (-1,1):
        shoulder=_object("Coat shoulder",None,rider,(-.01,side*.242,.64))
        _rotation_keys(shoulder,lambda t,s=side:(s*.025*math.sin(2*t),-.035+.075*math.sin(2*t+s*.55),s*.035*math.sin(t)))
        _line("Full cut wool sleeve",[(0,0,0),(.052,side*.06,-.09),(.143,side*.081,-.191)],.121,coat,shoulder,weights=[.85,1,.68])
        elbow=_object("Elbow",None,shoulder,(.143,side*.081,-.191))
        _oval("Gathered wool elbow",(0,0,.004),(.088,.09,.091),coat,elbow)
        _rotation_keys(elbow,lambda t,s=side:(.036*s*math.sin(t),-.10+.17*math.sin(2*t+s*.55),.035*s*math.cos(t)))
        _line("Forearm folds",[(0,0,0),(.094,-side*.009,.038),(.208,-side*.032,.10)],.086,coat,elbow,weights=[1,.90,.81])
        _oval("Fleece cuff",(.206,-side*.029,.101),(.064,.087,.078),fur,elbow,(0,-.48,0))
        _oval("Leather mitten",(.275,-side*.032,.124),(.080,.054,.054),leather,elbow,(0,-.23,0))
        _oval("Thumb",(.264,-side*.073,.148),(.040,.028,.032),leather,elbow)
        anchors.append(_object("Rein grip",None,elbow,(.311,-side*.046,.127)))
    return root,anchors[0],anchors[1]
