"""Center the complete photographed wordmark inside the fixed original medallion."""
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

OFFSET_Y = 240


def ease(v):
    t = np.clip(v, 0, 1)
    return t*t*(3-2*t)


def blend_clean(plate, uncaptioned, top):
    """Restore the old inscription from its unlettered donor, and lift the ruled flare."""
    h, w = top.shape
    yy, xx = np.mgrid[:h, :w]
    # The distant halo of the central flare is wide, while the rule narrows to a hairline.
    spread = 7 + 36*np.exp(-.5*((xx-626)/114)**2)
    horizontal = ease((xx-44)/32)*ease((1210-xx)/36)
    rule = horizontal*ease((spread+5-np.abs(yy-599))/7)
    distance = cv2.distanceTransform(np.uint8(top<4), cv2.DIST_L2, cv2.DIST_MASK_PRECISE)
    upper = ease((distance*-1+10)/7)
    # The unlettered source still has the native gold rule. Replace its narrow dry
    # footprint with a continuous local column of the photographed plate.
    top_row = np.clip(np.rint(599-spread-8).astype('int32'), 0, h-1)
    bot_row = np.clip(np.rint(599+spread+8).astype('int32'), 0, h-1)
    interp = np.clip((yy-top_row)/(bot_row-top_row), 0, 1)[:,:,None]
    dry_rule = uncaptioned[top_row,xx]*(1-interp)+uncaptioned[bot_row,xx]*interp
    dry_donor = np.rint(uncaptioned*(1-rule[:,:,None])+dry_rule*rule[:,:,None]).astype('uint8')
    # Blend across the near-black ground, retaining the true background everywhere else.
    env = np.maximum(upper,rule)
    # Restore the *continuous* bare top plate. Restricting restoration to
    # individual old letters would outline them in the donor's fine grain.
    ys,xs=np.where(top>16)
    hull=np.zeros_like(top)
    cv2.fillConvexPoly(hull,cv2.convexHull(np.column_stack((xs,ys)).astype('int32')),255)
    outside=cv2.distanceTransform(255-hull,cv2.DIST_L2,cv2.DIST_MASK_PRECISE)
    restoration=np.maximum(rule,ease((48-outside)/40))
    blank = np.rint(plate*(1-restoration[:,:,None])+dry_donor*restoration[:,:,None]).astype('uint8')
    return blank, np.rint(env*255).astype('uint8'), np.rint(rule*255).astype('uint8')


def shift(im):
    moved = Image.new(im.mode,im.size)
    moved.paste(im,(0,OFFSET_Y))
    return moved


def center(here, blank_native, upper_native, full, support, original, registration):
    assets=here.parent/'assets'
    proof=here.parent/'verification/wordmark-comparison'
    size=full.width
    n=len(upper_native)
    dry_donor=np.asarray(Image.open(here/'uncaptioned-globe.png').convert('RGB'))
    clean, surroundings, rule=blend_clean(blank_native,dry_donor,upper_native)
    ground=Image.fromarray(clean).resize((size,size),Image.Resampling.LANCZOS)
    ink=Image.open(assets/'globe-suite-glyphs.png').getchannel('B')
    # Transfer the antialiased edges and their local shadows together. In the
    # interior of each glyph the move is an exact integer texel copy.
    glyph_mask=np.asarray(ink)
    lower=np.uint8(glyph_mask>0)*255
    lower[:round(605*size/n)]=0
    lower=cv2.dilate(lower,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(13,13)))
    lower=cv2.GaussianBlur(lower,(9,9),1.6)
    upper=Image.fromarray(surroundings).resize((size,size),Image.Resampling.BICUBIC)
    group=Image.fromarray(np.maximum(np.asarray(upper),lower))
    def centered(src,mask=group):
        out=ground.copy()
        out.paste(src,(0,OFFSET_Y),mask)
        return out
    art=centered(full)
    src_static=Image.open(here/'registered-moving-tip-support.png').convert('RGB')
    centered(src_static).save(here/'registered-moving-tip-support.png',compress_level=7)
    centered(Image.fromarray(support),upper).save(assets/'globe-suite-sockets.png',compress_level=7)
    for name in ('globe-suite-glyphs.png','tac9-suite-lockup.png'):
        with Image.open(assets/name) as current:
            new=shift(current)
        new.save(assets/name,compress_level=8)
    art.save(assets/'globe-suite-artwork.png',compress_level=8)
    changed=np.any(np.asarray(art)!=original,axis=2)
    # The shader samples native untouched artwork away from the edit. Include
    # both the old and new overhangs, their filtering footprint and the flare.
    native_changed=cv2.resize(changed.astype('float32'),(n,n),interpolation=cv2.INTER_AREA)>0
    mask=cv2.dilate(np.uint8(native_changed)*255,np.ones((7,7),'uint8'))
    Image.fromarray(mask).save(assets/'globe-suite-replacement-mask.png',compress_level=8)
    Image.fromarray(mask).save(proof/'native-replacement-mask.png',compress_level=8)
    source=np.asarray(full)
    fixed=np.asarray(art)
    interior=glyph_mask[:size-OFFSET_Y]>250
    assert not np.any(fixed[OFFSET_Y:][interior]!=source[:-OFFSET_Y][interior])
    rule_solid=np.asarray(Image.fromarray(rule).resize((size,size),Image.Resampling.BILINEAR))==255
    assert not np.any(fixed[OFFSET_Y:][rule_solid[:-OFFSET_Y]]!=source[:-OFFSET_Y][rule_solid[:-OFFSET_Y]])
    contact=assets/'globe-suite-relief.json'
    data=json.loads(contact.read_text())
    v=OFFSET_Y/size
    for tip in data['dripOutlets']:
        tip['rootUV'][1]+=v
        for i in (1,3):tip['rectUV'][i]+=v
        for row in tip['rowsUV']:row[0]+=v
        tip['tipV']+=v
    for bead in data['beads']:bead[1]+=v
    for box in data['boundsUVTopLeft'].values():
        for i in (1,3):box[i]+=v
    data['dripUnderlayRect'][1]+=OFFSET_Y
    data['lockupOffsetPixels']=[0,OFFSET_Y]
    contact.write_text(json.dumps(data,indent=2))
    old_ys=np.where(glyph_mask>175)[0]
    report={'atlasSize':size,'translation':[0,OFFSET_Y],
            'upperAndLowerCorePixelsCopiedExactly':int(interior.sum()),
            'goldRuleCorePixelsCopiedExactly':int(rule_solid.sum()),
            'originalLockupInkExtentY':[int(old_ys.min()),int(old_ys.max())],
            'newLockupInkExtentY':[int(old_ys.min()+OFFSET_Y),int(old_ys.max()+OFFSET_Y)],
            'translatedOutletCount':len(data['dripOutlets'])}
    native_out=art.resize((n,n),Image.Resampling.LANCZOS)
    native_out.save(proof/'source-preserved-native.png')
    before=full.resize((405,405),Image.Resampling.LANCZOS)
    after=art.resize((405,405),Image.Resampling.LANCZOS)
    sheet=Image.new('RGB',(836,448),'#121418');draw=ImageDraw.Draw(sheet)
    for ix,(title,im) in enumerate([('Previous',before),('Centered',after)]):
        x=6+ix*418;draw.text((x+2,11),title,fill='white');sheet.paste(im,(x,36))
    sheet.save(proof/'source-preserved-comparison.png')
    registration['centering']=report
    # The base-source restoration runs before the final rigid centering pass.
    # Final authenticity is tested by registered correspondence, not unchanged y.
    (proof/'source-registration.json').write_text(json.dumps({'baseRestoration':registration,
              'centeredLockup':report},indent=2))
    (proof/'centered-layout.json').write_text(json.dumps(report,indent=2))
    print(json.dumps(report))
