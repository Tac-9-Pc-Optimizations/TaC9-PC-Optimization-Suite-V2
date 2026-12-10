"""Prepare the Suite desktop icon from the two registered Blender globe-face artworks."""
import argparse
from functools import lru_cache
from io import BytesIO
import hashlib
import json
from pathlib import Path
import struct

from PIL import Image, ImageDraw, ImageFilter


DESTINATION = Path(__file__).resolve().parent
SCENE = DESTINATION.parents[3]/'design-mockups/tac9-honey-globe-splash/assets'
SIZES = (16,20,24,32,40,48,64,96,128,256)


def save_png(im):
    output=BytesIO()
    im.save(output,format='PNG',optimize=True)
    return output.getvalue()


@lru_cache(maxsize=2)
def disc_alpha(width):
    # Registered circular outer bezel, antialiased in master resolution.
    mask=Image.new('L',(width*2,width*2),0)
    draw=ImageDraw.Draw(mask)
    draw.ellipse((1,1,width*2-2,width*2-2),fill=255)
    return mask.resize((width,width),Image.Resampling.LANCZOS)


def optical_icon(size,face,sockets,lockup):
    if size>=128:
        source=face.copy()
    else:
        source=sockets.copy()
        bounds=lockup.getchannel('A').getbbox()
        lettering=lockup.crop(bounds)
        # Below 64 pixels the ribs, gold outline and center separator compete
        # with thin strokes. Give the original two-line lettering more space.
        native_span=lettering.width/source.width
        # If the corrected master already has a wider inscription, preserve it.
        span=max(native_span,.90 if size<=32 else (.84 if size<=64 else .79))
        target_width=round(source.width*span)
        target_height=round(lettering.height*target_width/lettering.width)
        cap=round(source.height*.76)
        if target_height>cap:
            target_width=round(target_width*cap/target_height)
            target_height=cap
        lettering=lettering.resize((target_width,target_height),Image.Resampling.LANCZOS)
        # Keep the original registered center of the two rows. This preserves
        # the vertical position of the name even in optically enlarged icons.
        cx,cy=(bounds[0]+bounds[2])/2,(bounds[1]+bounds[3])/2
        left=round(min(max(0,cx-target_width/2),source.width-target_width))
        top=round(min(max(0,cy-target_height/2),source.height-target_height))
        source.alpha_composite(lettering,(left,top))
    source.putalpha(disc_alpha(source.width))
    # Windows places the small icons alongside square system icons. Reserve
    # one transparent antialiasing perimeter without shrinking the lettering.
    edge=1 if size<64 else (2 if size<128 else max(2,size//60))
    inner=source.resize((size-2*edge,size-2*edge),Image.Resampling.LANCZOS)
    if size<128:
        alpha=inner.getchannel('A')
        inner=inner.filter(ImageFilter.UnsharpMask(radius=.68,percent=115 if size<=48 else 65,threshold=3))
        inner.putalpha(alpha)
    result=Image.new('RGBA',(size,size))
    result.alpha_composite(inner,(edge,edge))
    return result


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--scene',type=Path,default=SCENE)
    parser.add_argument('--output',type=Path,default=DESTINATION)
    parser.add_argument('--strip',type=Path)
    args=parser.parse_args()
    args.output.mkdir(parents=True,exist_ok=True)
    names=['globe-suite-artwork.png','globe-suite-sockets.png','tac9-suite-lockup.png']
    face,sockets,lockup=[Image.open(args.scene/name).convert('RGBA') for name in names]
    assert face.width==face.height and face.width>=1024 and sockets.size==face.size and lockup.size==face.size
    assert lockup.getchannel('A').getbbox() and lockup.getchannel('A').getextrema()==(0,255)
    master=face.copy()
    master.putalpha(disc_alpha(master.width))
    # Retain the 4K artwork with the Blender master; this raster is decoded
    # into several native/UI icon slots during startup.
    display_size=min(master.width,1536)
    master.resize((display_size,display_size),Image.Resampling.LANCZOS).save(args.output/'TaC9-Suite-Emblem.png',optimize=True)
    images=[optical_icon(size,face,sockets,lockup) for size in SIZES]
    pngs=[save_png(img) for img in images]
    directory=bytearray(struct.pack('<HHH',0,1,len(SIZES)))
    offset=6+len(SIZES)*16
    for size,data in zip(SIZES,pngs):
        directory+=struct.pack('<BBBBHHII',size%256,size%256,0,0,1,32,len(data),offset)
        offset+=len(data)
    target=args.output/'TaC9-Suite-Desktop.ico'
    target.write_bytes(directory+b''.join(pngs))
    with Image.open(target) as icon:
        assert icon.ico.sizes()=={(n,n) for n in SIZES}
        for n,img in zip(SIZES,images):
            embedded=icon.ico.getimage((n,n)).convert('RGBA')
            assert embedded.tobytes()==img.tobytes()
            assert embedded.getpixel((0,0))[3]==0 and embedded.getpixel((n//2,n//2))[3]>250
    if args.strip:
        selected=[(n,img) for n,img in zip(SIZES,images) if n in (16,24,32,48,64,96,128,256)]
        strip=Image.new('RGB',(sum(max(48,n)+18 for n,_ in selected)+16,306),(17,21,28))
        x=9
        draw=ImageDraw.Draw(strip)
        for n,img in selected:
            w=max(48,n)
            strip.paste(img,(x+(w-n)//2,16+(256-n)//2),img)
            draw.text((x+w//2,284),str(n)+' px',anchor='mm',fill=(213,222,232))
            x+=w+18
        args.strip.parent.mkdir(parents=True,exist_ok=True)
        strip.save(args.strip)
    print(json.dumps({'artwork':names,'ico':str(target),'sizes':SIZES,'sha256':hashlib.sha256(target.read_bytes()).hexdigest().upper()}))


if __name__=='__main__': main()
