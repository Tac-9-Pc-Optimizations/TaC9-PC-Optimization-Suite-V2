"""Build the same foil coupon face used in the tree animation and the Home claim."""
import argparse
import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

project = Path(__file__).resolve().parents[1]
assets = project.parents[1] / "design-mockups/tac9-blender-ui-test/assets"
parser = argparse.ArgumentParser(description=__doc__)
offers = parser.add_mutually_exclusive_group()
offers.add_argument("--upgrade", action="store_true", help="Render the free Level 3 winner ticket.")
offers.add_argument("--discount", action="store_true", help="Render the $50 discount ticket.")
args = parser.parse_args()
issued = args.upgrade or args.discount
w, h = 1536, 768
art = Image.new("RGBA", (w, h))
draw = ImageDraw.Draw(art)
mask = Image.new("L", (w, h))
cut = ImageDraw.Draw(mask)
cut.rounded_rectangle((4, 4, w-5, h-5), 35, fill=255)
for x in (4, w-5):
    cut.ellipse((x-37, h//2-37, x+37, h//2+37), fill=0)
for y in range(h):
    shine = .5 + .5*math.cos((y/h-.24)*math.tau)
    draw.line((0,y,w,y),fill=(int(11+9*shine),int(39+19*shine),int(35+8*shine),255))
for offset, color, thickness in [(7,'#9d6532',9),(16,'#f2d595',5),(27,'#b68d50',2),(40,'#a18355',2)]:
    draw.rounded_rectangle((offset,offset,w-offset-1,h-offset-1),max(8,36-offset//2),outline=color,width=thickness)
for x in (1,w-2):
    for size,color,thickness in [(40,'#f0d39b',4),(51,'#ae8754',2)]:
        draw.ellipse((x-size,h/2-size,x+size,h/2+size),outline=color,width=thickness)

def crystal(x,y,size,color,thickness=2):
    for i in range(6):
        a=i*math.tau/6
        def coord(length,angle=0):
            return x+math.cos(a+angle)*length,y+math.sin(a+angle)*length
        draw.line(((x,y),coord(size)),fill=color,width=thickness)
        for stem in (.48,.7):
            bx,by=coord(size*stem)
            for sign in (-1,1):
                end=(bx+math.cos(a+sign*.77)*size*.21,by+math.sin(a+sign*.77)*size*.21)
                draw.line(((bx,by),end),fill=color,width=thickness)
for row in range(7):
    for col in range(14):
        px,py=64+col*112+(row%2)*56,65+row*108
        if px<w-54 and py<h-54:
            crystal(px,py,17+(col+row)%3*3,'#295049')
for x in (103,w-103):
    for y in (105,h-105):
        crystal(x,y,33,'#c9a96b',4)

def face(text,size,y,fill,outline=None,stroke=0):
    font=ImageFont.truetype(str(assets/'fonts/BarlowCondensed-BlackItalic.ttf'),size)
    left,top,right,bottom=draw.textbbox((0,0),text,font=font,stroke_width=stroke)
    draw.text(((w-(right-left))/2-left,y),text,anchor='lt',fill=fill,font=font,stroke_width=stroke,stroke_fill=outline)
face("TaC9 SUITE",61,66,'#edd3a0')
offer = "FREE OPTI" if args.upgrade else "$50 OFF" if args.discount else "CHRISTMAS GIFT"
size = 246 if issued else 174
y = 148 if issued else 178
face(offer,size,y+7,'#492c1c','#201e16',9)
face(offer,size,y,'#fff0c9','#b39559',4)
for left,right in [(300,740),(796,w-300)]:
    draw.line((left,385,right,385),fill='#d5b779',width=3)
draw.polygon([(768,370),(784,385),(768,400),(752,385)],fill='#ac1b35',outline='#f0cf8c',width=3)
face("TaC9 OS LEVEL 3 OPTI",91,417,'#fae6bd')
draw.rounded_rectangle((278,530,1258,685),radius=22,fill='#0c2f29',outline='#9b8155',width=3)
face("YOUR CLAIM CODE" if issued else "CHRISTMAS ROUND 2",34,551,'#d2b580')
# The app prints the issued code here after the server returns this PC's ticket.
if not issued:
    face("OPEN YOUR TICKET ON HOME",66,594,'#fff0cf')
art.putalpha(mask)
filename = "christmas-free-opti.webp" if args.upgrade else "christmas-discount.webp" if args.discount else "christmas-coupon.webp"
art.save(assets/filename,lossless=True,method=6)
