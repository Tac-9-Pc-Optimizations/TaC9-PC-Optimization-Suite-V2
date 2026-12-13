"""Make the six icon inlays on the original website ornament's unlettered finish.

Run with the site's working tree, Suite UI authoring folder and a scratch output
directory, followed by Render-Christmas-Social-Globes.cjs. Only the final
transparent front renders are shipped in the Suite.
"""
import argparse
import os
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter


NETWORKS = ("discord", "tiktok", "youtube", "x", "facebook", "github")


def unlettered_shell(website):
    # These are the exact upstream stages/pigments used by the shipped site.
    stage = website / "tmp/v113-art-enamel.py"
    source, end, _ = stage.read_text().partition("def source_row(")
    if not end:
        raise ValueError("Upstream enamel generator no longer has the expected casting stage")
    previous = Path.cwd()
    try:
        os.chdir(website)
        namespace = {}
        # OpenCV is used only by the site's subsequent TaC9 letter extraction.
        exec(compile(source.replace("import cv2 as cv", ""), str(stage), "exec"), namespace)
        return namespace["ornament"].copy()
    finally:
        os.chdir(previous)


def inlay(shell, mark, network):
    # Sample the flat official mark in projected front coordinates to compensate
    # for the globe's curved longitude. Its counters stay open at icon size.
    w, h = shell.size
    front = np.asarray(mark.crop(mark.getbbox()).resize((512, 512), Image.Resampling.LANCZOS))
    ratio = mark.getbbox()
    aspect = (ratio[2] - ratio[0]) / (ratio[3] - ratio[1])
    half_height = min(.425, .58/aspect)
    half_width = half_height * aspect
    half_band = w//4-4
    yy, xx = np.mgrid[0:h, -half_band:half_band+1]
    latitude = (yy/h-.5)*np.pi
    projected_x = np.sin(xx*2*np.pi/w)*np.cos(latitude)
    projected_y = np.sin(latitude)
    px = (projected_x/half_width+1) * 255.5
    py = ((projected_y+.025)/half_height+1) * 255.5
    ix = np.clip(np.floor(px).astype(int), 0, 510)
    iy = np.clip(np.floor(py).astype(int), 0, 510)
    fx, fy = np.clip(px-ix,0,1), np.clip(py-iy,0,1)
    coverage = ((1-fx)*(1-fy)*front[iy,ix] + fx*(1-fy)*front[iy,ix+1] +
                (1-fx)*fy*front[iy+1,ix] + fx*fy*front[iy+1,ix+1])
    coverage[(px<0)|(px>511)|(py<0)|(py>511)] = 0
    shape = Image.fromarray(coverage.astype(np.uint8))
    stroke = shape.filter(ImageFilter.MaxFilter(7))
    bevel = shape.filter(ImageFilter.MinFilter(5))
    shade = np.clip(.56 - projected_y*.64 - projected_x*.18, 0, 1)[...,None]
    face = np.array([218,193,149]) + shade*np.array([37,59,89])
    color = Image.fromarray(face.astype(np.uint8))
    for cx in [w//4, 3*w//4]:
        left = cx-half_band
        shell.paste((9,24,22), (left+2,5), stroke)
        shell.paste((119,65,28), (left+1,3), stroke)
        shell.paste((246,206,131), (left,0), stroke)
        shell.paste((255,234,187), (left,0), shape)
        shell.paste(color, (left,0), bevel)
    return shell


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("website", type=Path)
    ap.add_argument("ui", type=Path)
    ap.add_argument("scratch", type=Path)
    opts = ap.parse_args()
    opts.scratch.mkdir(exist_ok=True, parents=True)
    base = unlettered_shell(opts.website.resolve())
    for network in NETWORKS:
        with Image.open(opts.ui / "assets" / "socials" / f"{network}.png") as src:
            mark = src.getchannel("A")
        texture = inlay(base.copy(), mark, network)
        texture.save(opts.scratch / f"{network}-enamel.webp", quality=98, method=4)


if __name__ == "__main__":
    main()

