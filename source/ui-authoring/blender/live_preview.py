"""Keep the user-visible Blender window on the selected local test scene."""
import bpy
import json
import os
import time

ROOT = os.path.dirname(os.path.abspath(__file__))
CONTROL = os.path.join(ROOT, 'live-preview.json')
last_token = None


def refresh():
    global last_token
    try:
        with open(CONTROL, encoding='utf-8') as handle:
            control = json.load(handle)
        name = control.get('scene', 'splash-poster.blend')
        if name not in ('splash-poster.blend', 'gpu-studio.blend', 'splash-lightning.blend', 'emblem-discharge.blend', 'tac9-chamber.blend'):
            return 1.0
        target = os.path.join(ROOT, name)
        if not os.path.isfile(target):
            return 1.0
        token = (name, os.stat(target).st_mtime_ns, control.get('revision', 1))
        if token == last_token:
            return 1.0
        if bpy.data.filepath and bpy.data.is_dirty:
            backups = os.path.join(ROOT, 'live-backups')
            os.makedirs(backups, exist_ok=True)
            backup = os.path.join(backups, 'before-refresh-' + time.strftime('%Y%m%d-%H%M%S') + '.blend')
            bpy.ops.wm.save_as_mainfile(filepath=backup, copy=True)
        last_token = token
        bpy.ops.wm.open_mainfile(filepath=target, load_ui=False, use_scripts=False)
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type == 'VIEW_3D':
                    space = area.spaces.active
                    space.region_3d.view_perspective = 'CAMERA'
                    space.region_3d.view_camera_zoom = 12
                    space.overlay.show_overlays = False
                    space.shading.type = 'MATERIAL'
                    space.shading.use_scene_lights = True
                    space.shading.use_scene_world = True
                    if name in ('splash-lightning.blend', 'emblem-discharge.blend'):
                        space.shading.type = 'RENDERED'
                        space.shading.use_compositor = 'ALWAYS'
        print('LIVE PREVIEW:', target, flush=True)
    except Exception as error:
        print('LIVE PREVIEW WAIT:', str(error), flush=True)
    return 1.0


bpy.app.timers.register(refresh, first_interval=1.0, persistent=True)
