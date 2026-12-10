"""Bake the splash film and free-flying drops from the globe's gold and cobalt material."""
from pathlib import Path
import math
import sys
import numpy as np
from PIL import Image, ImageFilter


ROOT = Path(__file__).resolve().parent
UHD = '--uhd' in sys.argv
TILE = 896 if UHD else 448
AXIS = np.linspace(-1, 1, TILE, dtype=np.float32)
X, Y = np.meshgrid(AXIS, AXIS)
OPTICS = np.asarray(Image.open(ROOT / 'assets/syrup-optics.webp').convert('RGB')) / 255


def smooth_union(a, b, radius):
    overlap = np.maximum(radius - np.abs(a - b), 0) / radius
    return np.maximum(a, b) + overlap * overlap * radius * .25


def ellipse(cx, cy, rx, ry, angle=0):
    u = (X - cx) * math.cos(angle) + (Y - cy) * math.sin(angle)
    v = -(X - cx) * math.sin(angle) + (Y - cy) * math.cos(angle)
    return (1 - np.hypot(u / rx, v / ry)) * min(rx, ry)


def film_shape(seed):
    # Each impact has its own direction and mass distribution. The thick
    # pooled lower lip and broad lobes spread together on the glass.
    designs = {
        15: ([(-.06, .02, .49, .33, -.2), (-.38, .18, .31, .21, -.2),
              (.26, .28, .29, .17, .4), (.38, -.22, .26, .21, -.5),
              (-.32, -.23, .17, .19, .2)],
             [(-.45, -.05, -.68, -.09, -.82, -.19)], [(.78,-.56,.053),(.68,-.62,.025),(-.76,.38,.044)]),
        26: ([(-.03, .13, .41, .41, .3), (-.23, .40, .31, .18, -.2),
              (-.32, -.17, .23, .25, -.7), (.32, -.15, .21, .30, .42),
              (.43, -.40, .19, .14, -.3)], [], [(-.57,-.43,.084),(.69,-.46,.037),(.59,-.65,.026)]),
        91: ([(-.17, .02, .46, .30, .24), (.29, .21, .40, .19, .08),
              (.48, .08, .25, .18, -.45), (-.30, -.26, .25, .18, -.67)],
             [(-.11,-.12,-.04,-.46,.14,-.64)], [(-.70,-.14,.053),(.12,-.80,.040),(.31,-.55,.024)]),
        37: ([(.05, .18, .31, .43, -.3), (.03, .40, .29, .21, .10),
              (.19, -.16, .25, .26, .2), (-.28, -.02, .26, .21, .6),
              (-.42, -.19, .15, .18, -.55)], [], [(-.56,-.42,.086),(-.68,-.57,.038),(.53,-.11,.060)]),
        109: ([(-.17, -.06, .41, .30, .18), (.11, .21, .38, .25, .24),
               (.36, .09, .29, .19, -.6), (-.42, -.21, .22, .21, -.1)],
              [(.33, .04, .67, -.19, .72, -.38)], [(.73,-.51,.052),(-.47,.25,.045),(.61,.46,.074)]),
    }
    lobes, threads, beads = designs[seed]
    body = np.full_like(X,-3)
    for lobe in lobes:
        body = smooth_union(body, ellipse(*lobe), .115)
    for ax, ay, bx, by, cx, cy in threads:
        filament = np.full_like(X,-3)
        for t in np.linspace(0,1,45):
            x = (1-t)**2*ax + 2*t*(1-t)*bx + t*t*cx
            y = (1-t)**2*ay + 2*t*(1-t)*by + t*t*cy
            w = .013 + .073*(1-t)**2 + .012*t**12
            filament = np.maximum(filament,w-np.hypot(X-x,Y-y))
        body = smooth_union(body,filament,.068)
    for x,y,r in beads:
        body = np.maximum(body,ellipse(x,y,r,r*1.08))
    return body


def droplet_shape():
    # The tip points away from the lens along the drop's flight axis.
    body = .53 - np.hypot((X + .23) * .95, Y * 1.10)
    for travel in np.linspace(0, 1, 45):
        width = .36 * (1 - travel) ** 1.3 + .055 + .016 * travel ** 9
        blob = width - np.hypot(X - (.04 + .79 * travel), Y + .115 * math.sin(travel * 1.65))
        body = np.maximum(body, blob)
    return body


def rivulet_shape():
    # Vertical cavity left as the heavy patch slips. The meniscus stays broad
    # at either end of the narrow neck, like syrup drawn between two surfaces.
    u = np.clip((Y + .79) / 1.64, 0, 1)
    center = -.13 + .10 * np.sin(u * 5.1) + .07 * u
    half_width = .095 + .23 * (1 - u) ** 5 + .51 * u ** 3
    field = half_width - np.abs(X - center)
    body = np.minimum(field, np.minimum(Y + .79, .84 - Y))
    bulb = .22 - np.hypot(X + .15, (Y + .70) * 1.47)
    return smooth_union(body, bulb, .055)


def shade(sdf, seed, blue, flying=False):
    depth = np.maximum(sdf, 0)
    rim = 1 - np.exp(-depth / .085)
    phase = math.sin(seed * .73)
    lower_pool = np.clip(.46 + .64*Y + .13*np.sin(3*X+phase),0,1)
    # The center is a flowing shallow film. Only the outer meniscus and the
    # downhill edge carry a steep gradient; this avoids a folded-metal normal
    # pattern in the middle of each lobe.
    inner = .055 + .042*lower_pool + .027*np.exp(-((X+.18)**2+(Y-.23)**2)/.22)
    height = rim * inner + .042*np.exp(-((depth-.037)/.040)**2)*np.minimum(depth/.026,1)
    if flying:
        height = .50*np.sqrt(depth + .0001)
    # Smooth the deposited surface before calculating refraction / highlights.
    # A separable float blur keeps the shallow transparent center free from
    # quantization contours when it catches a grazing reflection.
    taps = np.exp(-np.arange(-6,7)**2/(2*2.1**2))
    taps /= taps.sum()
    blurred = np.apply_along_axis(lambda row: np.convolve(row,taps,mode='same'),0,height)
    blurred = np.apply_along_axis(lambda row: np.convolve(row,taps,mode='same'),1,blurred)
    dy,dx = np.gradient(blurred,AXIS[1]-AXIS[0])
    nz = 1/np.sqrt(1+dx*dx+dy*dy)
    nx, ny = -dx*nz,-dy*nz
    gy,gx = np.gradient(sdf,AXIS[1]-AXIS[0])
    length = np.maximum(np.hypot(gx,gy),.001)
    ox,oy = -gx/length,-gy/length
    lip = np.exp(-((depth-.043)/.039)**2)
    down = np.clip(.22+.78*oy,0,1) * lip
    side = np.clip(-.42*ox-.91*oy,0,1)
    # Beer-Lambert density gives the heavy pooled lip a darker core. Lighter
    # light transmitted through its underside produces the golden/cyan caustic.
    thin = np.array([.055,.59,.91] if blue else [1.,.67,.11])
    dense = np.array([.012,.22,.55] if blue else [.77,.30,.022])
    caustic = np.array([.13,.77,1.] if blue else [1.,.78,.28])
    white = np.array([.79,.96,1.] if blue else [1.,.95,.78])
    swirl_y = Y - .12*np.sin(3.5*X+phase) + .09*np.cos(1.6*Y-2*X)
    swirl = np.exp(-((swirl_y-.18)/.065)**2)*np.exp(-((X+.18)/.46)**2)
    density = np.clip(.35+.34*lower_pool+.25*lip-.09*swirl+.07*np.sin(3*X+2*Y+phase),0,1)
    light = thin + (dense-thin) * density[...,None]
    underside = down*.75 + .10*swirl*rim
    light += (caustic-light)*underside[...,None]
    # Project the amber/sapphire studio photograph into the spread sheet.
    # The softly varying refraction bends its bubbles, caustics and real
    # softbox reflections across the meniscus and the weighted lower lip.
    tilt = .45 * math.sin(seed*.93) + (.35 if flying else 0)
    pp = X*math.cos(tilt) - Y*math.sin(tilt)
    qq = X*math.sin(tilt) + Y*math.cos(tilt)
    u = .5 + pp*.55 + .087*nx + .058*np.sin(3.4*Y + seed*.3) + .075*phase
    v = .5 + qq*.40 + .073*ny + .062*np.sin(2.3*X - 1.7*Y + phase) + .18*math.sin(seed*.47)
    tw, th = OPTICS.shape[1]//2, OPTICS.shape[0]
    ix = (np.clip(u,0,1)*(tw-1)).astype(int)+(tw if blue else 0)
    iy = (np.clip(v,0,1)*(th-1)).astype(int)
    photograph = OPTICS[iy,ix] ** .82
    intensity = photograph.max(axis=2)
    if blue:
        # Sapphire takes on a clearer cerulean tone in a thin sheet.
        photograph[...,1] += .16*intensity*(1-photograph[...,1])
    glossy_center = (.37+.44*rim)[...,None]
    light = light*(1-glossy_center)+photograph*glossy_center
    # A long diffused studio softbox and two wet edge reflections. Internal
    # sheen varies gently with the film flow and retains visible transmission.
    bank = np.exp(-((swirl_y+.13+.13*X)/.096)**2) * np.exp(-((X+.21)/.35)**2)
    reflected = np.exp(-((nx+.24)/.29)**2-((ny+.51)/.32)**2)
    glint = .31*bank*rim + .28*reflected*np.exp(-depth/.12)
    panels = .20 + .80*np.clip((np.sin(5.0*X + 2.1*Y + phase) + .59) / .81,0,1)
    glint += 1.55*side**3*panels*np.exp(-((depth-.029)/.012)**2)
    glint += .55*side**3*panels*np.exp(-((depth-.049)/.033)**2)
    glint += .45*np.clip(.7*ox+.3*oy,0,1)**3*np.exp(-((depth-.012)/.006)**2)
    glint = np.clip(glint,0,.98)
    light += (white-light)*glint[...,None]
    optics_weight = .15*intensity + .11*np.mean(photograph,axis=2)**2
    opacity = np.clip(sdf/.007+.5,0,1)*np.clip(.43+.21*lower_pool+.18*lip+.06*swirl+.51*glint+.17*down+optics_weight,0,.99)
    if flying:
        opacity = np.clip(sdf/.007+.5,0,1)*np.clip(.64+.29*rim+.18*glint,0,.98)
    mask = Image.fromarray((np.clip(sdf/.01+.5,0,1)*255).astype('uint8'))
    shadow = Image.new("RGBA",(TILE,TILE))
    shadow.paste((5,5,8,58),(2,4),mask.filter(ImageFilter.GaussianBlur(2.8)))
    color = Image.fromarray((np.clip(np.dstack((light,opacity)),0,1)*255).astype('uint8'))
    return Image.alpha_composite(shadow,color)


def main():
    seeds = [15, 26, 91, 37, 109]
    atlas = Image.new("RGBA", (TILE * (len(seeds) + 2), TILE * 2))
    shapes = [film_shape(seed) for seed in seeds] + [droplet_shape(), rivulet_shape()]
    for column, sdf in enumerate(shapes):
        for row in range(2):
            atlas.paste(shade(sdf, (seeds + [0, 11])[column], bool(row), column == len(seeds)), (column * TILE, row * TILE))
    filename = "glass-honey-atlas-2160.png" if UHD else "glass-honey-atlas.png"
    atlas.save(ROOT / "assets" / filename, optimize=True)


if __name__ == "__main__":
    main()
