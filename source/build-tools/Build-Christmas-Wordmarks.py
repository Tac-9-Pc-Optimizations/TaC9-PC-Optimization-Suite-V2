"""Replate the released artwork for the Christmas theme. The original alpha
and engraved highlights remain registered to the Suite's contour animations.

Usage: python Build-Christmas-Wordmarks.py <PremiumUI authoring assets>
"""
from pathlib import Path
import argparse
import numpy as np
from PIL import Image


def ramp(x, stops):
    values = np.asarray([rgb for _, rgb in stops], dtype=np.float32)
    points = np.asarray([at for at, _ in stops])
    return np.stack([np.interp(x, points, values[:, i]) for i in range(3)], axis=-1) / 255


def finish(image):
    src = np.asarray(image.convert('RGBA'))
    rgb = src[:, :, :3].astype(np.float32) / 255
    red, green, blue = rgb.transpose(2, 0, 1)
    y = np.linspace(0, 1, src.shape[0])[:, None]
    def blend(base, surface, mask):
        mix = np.clip(mask, 0, 1)[:, :, None]
        return base*(1-mix) + surface*mix
    # The neutral metal faces in Classic become fir-green enamel. Retain a
    # light, frosted specular tip and the same engraved shading and silhouette.
    fir = ramp(.23*red + .66*green + .11*blue, [
        (0,(3,10,7)), (.09,(10,31,22)), (.28,(20,63,44)), (.47,(34,101,68)),
        (.68,(70,153,95)), (.82,(118,202,143)), (.96,(157,225,179)), (1,(208,244,216))])
    ruby = ramp(.12*red + .22*green + .66*blue, [
        (0,(23,11,14)), (.16,(69,17,33)), (.36,(128,24,49)),
        (.52,(171,37,62)), (.70,(208,67,85)), (.83,(237,107,112)), (1,(255,189,168))])
    brass = ramp(np.clip(.40*red+.60*green+.12*(.52-y), 0, 1), [
        (0,(16,22,14)), (.24,(52,46,26)), (.43,(105,77,43)), (.61,(161,116,66)),
        (.78,(207,160,95)), (.9,(231,193,136)), (1,(255,232,182))])
    result = blend(fir, ruby, (blue - .57*red - .43*green - .001) / .084)
    result = blend(result, brass, (np.minimum(red,green*1.39)-blue-.008) / .083)
    out = np.empty_like(src)
    out[:,:,:3] = np.uint8(np.clip(result*255 + .5, 0, 255))
    out[:,:,3] = src[:,:,3]
    return Image.fromarray(out)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('assets', type=Path)
    assets = parser.parse_args().assets.resolve()
    destination = assets / 'christmas-wordmarks'
    destination.mkdir(exist_ok=True)
    for master in sorted((assets / 'wordmarks').glob('*_Wordmark.png')):
        canonical = assets / 'wordmarks-yellow-outline' / (master.stem + '@3x.png')
        # CPU Monitor has a released master, and no separate navigation raster.
        raster = Image.open(canonical if canonical.exists() else master).convert('RGBA')
        if not canonical.exists():
            raster.thumbnail((1350,200),Image.Resampling.LANCZOS)
        plated = finish(raster)
        path = destination / (master.stem + '.webp')
        plated.save(path, lossless=True, quality=100, method=6, exact=True)
        with Image.open(path) as check:
            assert np.array_equal(np.asarray(raster.getchannel('A')), np.asarray(check.getchannel('A')))
        print(path.name, plated.size, path.stat().st_size)
