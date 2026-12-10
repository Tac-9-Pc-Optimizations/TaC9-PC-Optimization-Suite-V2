"""Reopen the packed master in Blender and render three camera checkpoints."""
import bpy
import json
import struct
import sys
from pathlib import Path
import numpy as np

path=Path(sys.argv[sys.argv.index('--')+1])
path.mkdir(parents=True,exist_ok=True)
scene=bpy.context.scene
missing=[i.name for i in bpy.data.images if i.users and i.source=='FILE' and not i.packed_file]
assert not missing,missing
assert not bpy.data.libraries,[x.name for x in bpy.data.libraries]
tips=[x for x in scene.objects if 'tac9OriginalTip' in x]
cells=[x for x in scene.objects if x.name.startswith('Reservoir ') and len(x.name)==12]
pendants=[x for x in scene.objects if 'weighted pendant' in x.name]
glasses=[x for x in scene.objects if x.name.startswith('Glass impact ')]
assert len(tips)==30 and len(cells)==19 and len(pendants)==19,(len(tips),len(cells),len(pendants))
assert all(len(x.data.shape_keys.key_blocks)==16 for x in tips)
def tip_times(f):
    scene.frame_set(f)
    return np.array([x.data.shape_keys.eval_time for x in tips])
assert np.max(np.abs(tip_times(0)-tip_times(80)))>1
result={'allFileTexturesPacked':True,'linkedLibraries':0,'photoTipVolumes':len(tips),'animatedValvePosesPerTip':16,'activeReservoirs':len(cells),'weightedPendants':len(pendants),'glassObjects':[x.name for x in scene.objects if 'glass' in x.name.lower() and x.type=='MESH'],'heroResolution':[3840,2160],'fps':scene.render.fps,'camera':scene.camera.name,'frameStart':scene.frame_start,'frameEnd':scene.frame_end,'checkpoints':{}}
for which,frame,res,samples in [('TaC9-Studio-Hero-4K',84,100,28),('glass-over-workspace',487,32,8),('glass-clear',590,32,8)]:
    scene.frame_set(frame)
    scene.render.resolution_percentage=res;scene.cycles.samples=samples
    scene.render.filepath=str(path/(which+'.png'))
    bpy.ops.render.render(write_still=True)
    img=bpy.data.images.load(scene.render.filepath,check_existing=False)
    w,h=img.size;rgba=np.empty(w*h*4,np.float32);img.pixels.foreach_get(rgba)
    visible=int(np.count_nonzero(rgba[3::4]>.014))
    result['checkpoints'][which]={'frame':frame,'dimensions':[w,h],'pixelsWithAlpha':visible}
    if frame==84:assert visible==w*h
    if frame==487:assert .01*w*h<visible<.95*w*h
    if frame==590:assert visible==0
    bpy.data.images.remove(img)
(path/'blender-verification.json').write_text(json.dumps(result,indent=2))
print(json.dumps(result))

