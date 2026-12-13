"""Bake the six ice crystal silhouettes used by the Christmas splash."""
from math import cos, sin, pi
from pathlib import Path
from PIL import Image, ImageDraw

SIZE = 224
SCALE = 3
AXIS = (SIZE * SCALE - 1) / 2
LIGHT = (246, 253, 255, 255)
BLUE = (115, 192, 223, 235)
RIM = (70, 142, 178, 185)
# Plate radius, rib width, branch height and branch length for each morphology.
FORMS = [
    (0.14, .027, [(0.32,.32),(.47,.30),(.62,.25),(.78,.14)]),
    (0.25, .039, [(0.51,.32),(.70,.24),(.84,.11)]),
    (0.14, .033, [(0.37,.44),(.55,.28),(.72,.22)]),
    (0.29, .044, [(0.56,.34),(.74,.20)]),
    (0.18, .022, [(0.31,.27),(.42,.36),(.56,.30),(.71,.22),(.83,.13)]),
    (0.20, .037, [(0.42,.42),(.63,.32),(.81,.16)]),
]

def render(index, settings):
    crystal = Image.new("RGBA", (SIZE*SCALE, SIZE*SCALE))
    draw = ImageDraw.Draw(crystal)
    radius, rib, forks = settings
    span = AXIS * .93

    def project(x, y):
        return AXIS + span*x, AXIS + span*y

    def facet(points, color):
        draw.polygon([project(x,y) for x,y in points], fill=color)

    def blade(start, end, halfwidth):
        x,y = start
        dx,dy = end[0]-x,end[1]-y
        length = (dx*dx+dy*dy)**.5
        nx,ny = -dy/length*halfwidth,dx/length*halfwidth
        left=(x+dx*.56+nx,y+dy*.56+ny)
        right=(x+dx*.56-nx,y+dy*.56-ny)
        facet([start,left,end,right],RIM)
        inset=(x+dx*.09,y+dy*.09)
        facet([inset,left,end],LIGHT if nx+ny<0 else BLUE)
        facet([inset,right,end],BLUE if nx+ny<0 else LIGHT)

    for arm in range(6):
        angle=(arm/3-.5)*pi
        ux,uy=cos(angle),sin(angle)
        def axis(distance):
            return ux*distance,uy*distance
        blade(axis(radius*.65),axis(1),rib*1.7)
        for level,(height,length) in enumerate(forks):
            for direction in (-1,1):
                a=angle+direction*pi/3
                vx,vy=cos(a),sin(a)
                x,y=axis(height)
                blade((x-ux*.015,y-uy*.015),(x+vx*length,y+vy*length),rib*1.15)
                if length>=.29 and index in (0,2,4,5):
                    x+=vx*length*.57
                    y+=vy*length*.57
                    blade((x,y),(x+ux*length*.41,y+uy*length*.41),rib*.55)
        if index in (1,3,5):
            # Hollow spear points add a plate-like end to the broader crystals.
            start=axis(.72)
            near=axis(.86)
            tip=axis(.984)
            for direction in (-1,1):
                edge=(near[0]-uy*.065*direction,near[1]+ux*.065*direction)
                blade(start,edge,rib*.39)
                blade(edge,tip,rib*.39)

    def hexagon(scale):
        return [(scale*cos(i*pi/3-pi/2),scale*sin(i*pi/3-pi/2)) for i in range(6)]
    ring, inner = hexagon(radius),hexagon(radius*.65)
    for i in range(6):
        j=(i+1)%6
        facet([ring[i],ring[j],inner[j],inner[i]],(LIGHT,BLUE,RIM,BLUE,LIGHT,BLUE)[i])
        facet([(0,0),inner[i],inner[j]],(182,226,245,140) if i%2 else (235,249,255,192))
    return crystal.resize((SIZE,SIZE), Image.Resampling.LANCZOS)

atlas = Image.new("RGBA",(SIZE * len(FORMS),SIZE))
for i,form in enumerate(FORMS):
    atlas.paste(render(i,form),(i*SIZE,0))
atlas.save(Path(__file__).with_name("ice-crystals.webp"),lossless=True,method=6)

