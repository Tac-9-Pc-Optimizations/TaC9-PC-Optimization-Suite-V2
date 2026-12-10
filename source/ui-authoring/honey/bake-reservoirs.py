"""Blender Cycles reservoir asset. Run: blender -b -P bake-reservoirs.py -- --cells 0,1
Run without --cells to render the complete atlas and save the editable multi-scene .blend.
Pack rendered images: python bake-reservoirs.py --pack (requires Pillow).
"""
import argparse
import json
import math
from pathlib import Path
import random
import sys

ROOT = Path(__file__).resolve().parent
WORK = ROOT / "verification" / "reservoir-bake"
ASSETS = ROOT / "assets"
DATA = json.loads((ASSETS / "honey-premium-cells.json").read_text(encoding="utf-8-sig"))
RESOLUTION = 640
TILE = 512
CAMERA_SPAN = 2.92

def smooth(a, b, t):
    t = max(0., min(1., (t-a)/(b-a)))
    return t*t*(3.-2.*t)

class Reservoir:
    def __init__(self, index):
        self.index = index
        source = DATA["sources"][index]
        self.color = source["color"]
        self.left,top,self.width,_=source["mappedRect"]
        lip,bottom=source["mappedNeck"]
        self.height = 2*(bottom-top)/self.width
        self.rows=[tuple((x-self.left)*2/self.width-1 for x in pair) for pair in source["openingRows"]]
        self.lip = (lip-self.left)*2/self.width-1
        self.phase = .79+index*2.399963
        self.rng = random.Random(4591+index*37)
        self.flip = 1 if index%3 else -1

    def bounds(self, v):
        # The same photographed scanline boundaries are consumed by the raw Suite renderer.
        at=max(0.,min(1.,v))*(len(self.rows)-1);lo=int(at);hi=min(lo+1,len(self.rows)-1)
        return tuple(a+(b-a)*(at-lo) for a,b in zip(self.rows[lo],self.rows[hi]))

    def y(self, v):
        return self.height*(.5-v)

    def top(self,x,v):
        a,b=self.bounds(v)
        d=max(0.,min(x-a,b-x,v*self.height))
        basin=1-math.exp(-d/.085)
        # A broad, asymmetric curling shoulder and its shadow trough form the principal fold.
        ph=self.phase
        u=x*self.flip
        crest=.28+.23*u+.112*math.sin(u*2.32+ph)+.06*math.sin(u*.84-ph*.35)
        ridge=.20*math.exp(-((v-crest)/.09)**2)*(.84+.16*math.cos(u*1.7+ph))
        trough=-.10*math.exp(-((v-crest-.108)/.066)**2)
        shoulder=.05*math.sin(4.1*u+2.9*v+ph)*math.sin(2.0*v-ph*.3)
        lower=.26*math.exp(-((x-self.lip-.09*math.sin(ph))/.39)**2-((v-.88)/.17)**2)
        ridge2=.057*math.exp(-((v-.71+.07*math.sin(4*u+ph)+.12*u)/.046)**2)
        bowl=.155+.12*math.sqrt(max(0.,1.-(.84*x)**2))
        # Steep outside curvature catches the narrow white lamp from off camera.
        return -.10+basin*(bowl+ridge+trough+shoulder+ridge2)+lower+.046*math.exp(-((d-.045)/.035)**2)

def pack():
    import numpy as np
    from PIL import Image
    atlas=Image.new("RGB",(5*TILE,4*TILE),(5,4,4))
    for i in range(len(DATA["sources"])):
        model=Reservoir(i)
        frame=Image.open(WORK/f"cell-{i:02}.png").convert("RGB")
        # Invert the ortho image parametrization row-by-row so the real screen aperture
        # can drain and narrow while retaining this particular cell's optical photograph.
        rows=np.empty((TILE,TILE,3),dtype=np.uint8)
        for j in range(TILE):
            v=(j+.5)/TILE
            a,b=model.bounds(v);y=(.5-model.y(v)/CAMERA_SPAN)*frame.height
            ax=(.5+a/CAMERA_SPAN)*frame.width;bx=(.5+b/CAMERA_SPAN)*frame.width
            strip=frame.transform((TILE,1),Image.Transform.EXTENT,(ax,y-.5,bx,y+.5),Image.Resampling.BICUBIC)
            rows[j]=np.asarray(strip)[0]
        atlas.paste(Image.fromarray(rows),((i%5)*TILE,(i//5)*TILE))
    atlas.save(ASSETS/"reservoir-cycles.webp",quality=97,method=6)
    print("Wrote",ASSETS/"reservoir-cycles.webp")

def render(selected,samples):
    import bpy
    from mathutils import Vector
    WORK.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version=0
    prefs=bpy.context.preferences.addons["cycles"].preferences
    gpu=False
    for api in ("OPTIX","CUDA","HIP","METAL","ONEAPI"):
        try:
            prefs.compute_device_type=api;prefs.refresh_devices()
            if any(d.type==api for d in prefs.devices):
                for d in prefs.devices:d.use=d.type==api
                gpu=True;break
        except (TypeError,RuntimeError): pass
    reference=bpy.data.images.load(str(ASSETS/"syrup-optics.webp"))
    reference.pack()
    def material(name):
        m=bpy.data.materials.new(name);m.use_nodes=True
        return m,m.node_tree.nodes,m.node_tree.links
    def node(nodes,kind,loc):
        n=nodes.new(kind);n.location=loc;return n
    for idx in selected:
        model=Reservoir(idx);blue=model.color==1
        label=f"{idx+1:02}  {'Cobalt' if blue else 'Amber'}"
        scene=bpy.context.scene if len(selected)==1 or idx==selected[0] else bpy.data.scenes.new(label)
        scene.name=label+" reservoir"
        bpy.context.window.scene=scene
        world=bpy.data.worlds.new(label+" studio");world.use_nodes=True;scene.world=world
        world.node_tree.nodes.get("Background").inputs[0].default_value=(.08,.08,.09,1)
        world.node_tree.nodes.get("Background").inputs[1].default_value=.2
        scene.render.engine='CYCLES';scene.cycles.device='GPU' if gpu else 'CPU'
        scene.cycles.samples=samples;scene.cycles.use_denoising=True;scene.cycles.max_bounces=12
        scene.cycles.transmission_bounces=10;scene.cycles.glossy_bounces=5
        scene.render.resolution_x=scene.render.resolution_y=RESOLUTION
        scene.render.resolution_percentage=100
        scene.render.image_settings.file_format='PNG';scene.render.image_settings.color_mode='RGB'
        scene.render.film_transparent=False;scene.view_settings.view_transform='AgX'
        scene.view_settings.look='AgX - Medium High Contrast';scene.view_settings.exposure=-.3
        def link(obj):
            scene.collection.objects.link(obj);return obj
        def mesh(name,verts,faces,mat):
            data=bpy.data.meshes.new(name);data.from_pydata(verts,[],faces);data.update()
            ob=link(bpy.data.objects.new(name,data));data.materials.append(mat)
            for p in data.polygons:p.use_smooth=True
            return ob
        liquid,nodes,links=material(label+" • thick optical syrup")
        bsdf=nodes.get("Principled BSDF");bsdf.inputs['Transmission Weight'].default_value=1
        bsdf.inputs['Roughness'].default_value=.087
        bsdf.inputs['IOR'].default_value=1.49
        bsdf.inputs['Base Color'].default_value=(.79,.94,1,1) if blue else (1,.96,.60,1)
        bsdf.inputs['Coat Weight'].default_value=.16;bsdf.inputs['Coat Roughness'].default_value=.045
        absorption=node(nodes,'ShaderNodeVolumeAbsorption',(-240,-270))
        absorption.inputs['Color'].default_value=(.014,.29,.97,1) if blue else (.99,.66,.04,1)
        absorption.inputs['Density'].default_value=2.85
        links.new(absorption.outputs[0],nodes.get('Material Output').inputs['Volume'])
        nx,ny=80,116;vs=[]
        for j in range(ny+1):
            v=j/ny;a,b=model.bounds(v)
            for k in range(nx+1):
                x=a+(b-a)*k/nx;vs.append((x,model.y(v),model.top(x,v)))
        front=len(vs);vs.extend([(x,y,-.32) for x,y,z in vs[:front]])
        fs=[]
        for j in range(ny):
            for k in range(nx):
                a=j*(nx+1)+k;b=a+1;c=a+nx+1;d=c+1
                fs.extend([(a,c,d,b),(a+front,b+front,d+front,c+front)])
        boundary=list(range(nx+1))+[j*(nx+1)+nx for j in range(1,ny+1)]
        boundary+=[ny*(nx+1)+k for k in range(nx-1,-1,-1)]+[j*(nx+1) for j in range(ny-1,0,-1)]
        fs.extend([(a,b,b+front,a+front) for a,b in zip(boundary,boundary[1:]+boundary[:1])])
        body=mesh(label+" • meniscus, rolled fold and outlet",vs,fs,liquid)
        body['index']=idx;body['ior']=1.49
        bed,nodes,links=material(label+" • recessed bed and reflected caustics")
        bsdf=nodes.get('Principled BSDF');bsdf.inputs['Roughness'].default_value=.37;bsdf.inputs['Metallic'].default_value=.34
        coords=node(nodes,'ShaderNodeTexCoord',(-760,30));mapping=node(nodes,'ShaderNodeMapping',(-560,30))
        links.new(coords.outputs['Generated'],mapping.inputs['Vector'])
        mapping.inputs['Location'].default_value=((.51 if blue else .015)+.06*model.rng.random(),.09+.12*model.rng.random(),0)
        mapping.inputs['Scale'].default_value=(.37,.68,1)
        img=node(nodes,'ShaderNodeTexImage',(-320,30));img.image=reference;links.new(mapping.outputs[0],img.inputs[0])
        mix=node(nodes,'ShaderNodeMixRGB',(-95,30));mix.blend_type='MIX';mix.inputs[0].default_value=.46
        mix.inputs[1].default_value=(.065,.13,.22,1) if blue else (.23,.145,.04,1);links.new(img.outputs['Color'],mix.inputs[2])
        links.new(mix.outputs[0],bsdf.inputs['Base Color'])
        links.new(mix.outputs[0],bsdf.inputs['Emission Color']);bsdf.inputs['Emission Strength'].default_value=.38
        mesh(label+" • back of cavity",[(-1.6,-1.7,-.35),(1.6,-1.7,-.35),(1.6,1.7,-.35),(-1.6,1.7,-.35)],[(0,1,2,3)],bed)
        # A narrow, inset rim on the bed resolves thickness as it refracts through the rolled front.
        liner,nodes,links=material(label+" • dark anodized inset")
        liner_bsdf=nodes.get('Principled BSDF');liner_bsdf.inputs['Base Color'].default_value=(.009,.012,.017,1)
        liner_bsdf.inputs['Metallic'].default_value=.68;liner_bsdf.inputs['Roughness'].default_value=.26
        edge=[(model.bounds(j/ny)[0],model.y(j/ny)) for j in range(ny+1)]
        edge += [(model.bounds(j/ny)[1],model.y(j/ny)) for j in range(ny,-1,-1)]
        outline=[(x*s,y*s,-.332) for s in (.995,.951) for x,y in edge]
        n=len(edge);faces=[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
        mesh(label+" • refracted inset edge",outline,faces,liner)
        air,nodes,links=material(label+" • trapped air")
        nodes.remove(nodes.get('Principled BSDF'))
        glass=node(nodes,'ShaderNodeBsdfGlass',(-220,0));glass.inputs['IOR'].default_value=1/1.49;glass.inputs['Roughness'].default_value=.045
        links.new(glass.outputs[0],nodes.get('Material Output').inputs['Surface'])
        for k in range(10):
            v=model.rng.uniform(.2,.84);a,b=model.bounds(v);x=model.rng.uniform(a+.13,b-.13)
            radius=model.rng.uniform(.009,.029) if k>1 else model.rng.uniform(.037,.049)
            z=model.top(x,v)-radius*2.25-model.rng.uniform(.014,.09)
            bpy.ops.mesh.primitive_uv_sphere_add(segments=20,ring_count=12,radius=radius,location=(x,model.y(v),z))
            bubble=bpy.context.object;bubble.name=label+f" • air inclusion {k+1}";bubble.scale=(1,.91,1.04);bubble.data.materials.append(air)
            for f in bubble.data.polygons:f.use_smooth=True
        def light(name,xyz,energy,color,size,size_y,target=(0,0,0)):
            data=bpy.data.lights.new(label+" "+name,'AREA');data.energy=energy;data.color=color;data.shape='RECTANGLE';data.size=size;data.size_y=size_y
            lamp=link(bpy.data.objects.new(data.name,data));lamp.location=xyz;lamp.rotation_euler=(Vector(target)-Vector(xyz)).to_track_quat('-Z','Y').to_euler()
        ph=model.phase
        light("large diffused window",(-2.15,1.55,3.8),130,(.87,.93,1) if blue else (1,.92,.74),1.45,3.4)
        light("narrow rim strip",(1.5+.23*math.sin(ph),.55,2.8),72,(.81,.92,1),.20,3.3)
        light("low wide bounce",(.31,-2.38,1.8),115,(.51,.77,1) if blue else (1,.72,.31),2.4,.56)
        light("caustic kicker",(-2.5,-.75,.9),105,(.28,.64,1) if blue else (1,.65,.26),.53,.83)
        camdata=bpy.data.cameras.new(label+" orthographic");camdata.type='ORTHO';camdata.ortho_scale=CAMERA_SPAN
        cam=link(bpy.data.objects.new(camdata.name,camdata));cam.location=(0,0,5.3);cam.rotation_euler=(0,0,0);scene.camera=cam
        scene.render.filepath=str(WORK/f"cell-{idx:02}.png")
        bpy.ops.render.render(write_still=True,scene=scene.name)
        print('Completed optical reservoir',idx,flush=True)
    if len(selected)==len(DATA['sources']):
        bpy.context.window.scene=bpy.data.scenes.get('02  Amber reservoir') or bpy.data.scenes[0]
        for scene in bpy.data.scenes:scene.render.filepath='//renders/'+scene.name
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=='VIEW_3D':area.spaces.active.region_3d.view_perspective='CAMERA'
        destination=ROOT/'source'/'TaC9-Honey-Reservoirs.blend';destination.parent.mkdir(exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(destination),compress=True)
        print('Saved editable',destination,flush=True)

if __name__=='__main__':
    args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else sys.argv[1:]
    parser=argparse.ArgumentParser();parser.add_argument('--cells');parser.add_argument('--samples',type=int,default=72);parser.add_argument('--pack',action='store_true')
    opts=parser.parse_args(args)
    if opts.pack:pack()
    else:render([int(i) for i in opts.cells.split(',')] if opts.cells else list(range(len(DATA['sources']))),opts.samples)
