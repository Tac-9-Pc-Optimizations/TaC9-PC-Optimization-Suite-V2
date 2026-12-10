"""Build SUITE from the physical S of the source globe and its measured cuts."""
from pathlib import Path
import cv2,numpy as np
from PIL import Image,ImageDraw

def smooth(x):
    x=np.clip(x,0,1)
    return x*x*(3-2*x)


def source_s(ref):
    y,x=np.mgrid[:ref.shape[0],:ref.shape[1]]
    mask=(y>=614)&(y<=814)&(x>=581)&(x<914)
    boundary=np.interp(y[:,0],[613,644,677,704,721,745,767,811],[678,643,638,635,636,640,614,582])[:,None]
    mask&=x>=boundary
    # Remove the halo reflected by the medallion above the start of the S.
    mask&=~((x<690)&(y<622))
    bright=(ref.max(2)>53)&mask
    n,labels,stats,_=cv2.connectedComponentsWithStats(bright.astype(np.uint8))
    large=labels==np.argmax(stats[1:,4])+1
    kernel=cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(11,11))
    a=cv2.morphologyEx(large.astype(np.uint8)*255,cv2.MORPH_CLOSE,kernel)
    a=cv2.dilate(a,np.ones((5,5),np.uint8))
    a=np.rint(cv2.GaussianBlur(a,(5,5),.85)*mask).astype(np.uint8)
    x0,y0,x1,y1=Image.fromarray(a).getbbox()
    layer=np.dstack([ref,a])[y0:y1,x0:x1].copy()
    # The two incisions are open slots. In the source their golden wet lips
    # nearly touch but the black metal plate is clearly visible through them.
    # Keep that opening even under a much brighter silver material.
    channels=np.zeros(layer.shape[:2],np.uint8)
    for opening in [
        [(147,54),(232,54),(245,57),(271,57),(323,39),(323,75),(279,73),(250,67),(233,68),(143,69)],
        [(0,118),(52,119),(86,125),(190,125),(186,139),(52,140),(28,141),(0,151)]]:
        cv2.fillPoly(channels,[np.asarray(opening,np.int32)],255)
    soft=cv2.GaussianBlur(channels,(3,3),.55)
    layer[:,:,3]=np.rint(layer[:,:,3]*(1-soft/255)).astype(np.uint8)
    return layer


def sample(photo,sx,sy):
    return cv2.remap(photo,(sx+np.zeros_like(sy)).astype('float32'),(sy+np.zeros_like(sx)).astype('float32'),cv2.INTER_CUBIC,borderMode=cv2.BORDER_REPLICATE)


def make_glyph(ref,char,width,h=200):
    # Upright construction first; the +.39 rake is the physical globe S rake.
    inset=13;pad=9;s=.39;thickness=62
    if char=='U':
        outline=[(0,0),(thickness,0),(thickness,h-66),(71,h-57),(width-71,h-57),(width-thickness,h-66),(width-thickness,0),(width,0),(width,h-43),(width-32,h-4),(width-47,h),(32,h),(0,h-33)]
    elif char=='I':
        outline=[(11,0),(width,0),(width,h-15),(width-12,h),(0,h),(0,14)]
    elif char=='T':
        outline=[(17,0),(width,0),(width-10,44),(width-21,57),(width*.67,57),(width*.67,h-10),(width*.67-10,h),(width*.34,h),(width*.34,57),(0,57),(0,15)]
    else:
        outline=[(19,0),(width,0),(width-10,40),(width-22,52),(thickness,52),(thickness,h*.36),(width-17,h*.36),(width-21,h*.57),(width-32,h*.62),(thickness,h*.62),(thickness,h-53),(width,h-53),(width-12,h-10),(width-25,h),(0,h),(0,20)]
    scale=3
    pts=np.array([((x+s*(h-y)+pad)*scale,(y+pad)*scale) for x,y in outline]).round().astype('int32')
    hh=round((h+2*pad)*scale);ww=round((width+s*h+2*pad)*scale)
    mask=np.zeros((hh,ww),np.uint8);cv2.fillPoly(mask,[pts],1)
    d=(cv2.distanceTransform(mask,cv2.DIST_L2,5)-cv2.distanceTransform(1-mask,cv2.DIST_L2,5))/scale
    gy,gx=np.gradient(cv2.GaussianBlur(d,(0,0),2.4));nx=gx*scale;ny=gy*scale
    y,x=np.mgrid[:hh,:ww]/scale;v=np.clip((y-pad)/h,0,1);u=np.clip((x-pad-s*(h-(y-pad)))/width,0,1)
    # Broad highlights come from the blue metal of the original S, on the same
    # physical face before its wet bevel. This preserves the photographed grain.
    sx=696+143*u-25*v;sy=635+25*v-4*u
    blue=sample(ref,sx,sy).astype(np.float32)
    lum=blue.mean(2)
    smoothblue=cv2.GaussianBlur(blue,(0,0),scale*2.7)
    brushed=sample(ref,700+np.mod((x+y*.25)*.74,91),642+np.mod(y*.1,10)).astype(np.float32)
    brushed=(brushed-cv2.GaussianBlur(brushed,(0,0),3.8)).mean(2)
    studio=.88+.16*np.cos((u*.58+v*.70-.12)*np.pi)
    center=np.stack([(8+.36*smoothblue[:,:,0])*studio+brushed*.52,
                     (18+.91*smoothblue[:,:,1])*studio+brushed*.52,
                     (36+.89*smoothblue[:,:,2])*studio+brushed*.52],2)
    # Rounded bevel normals smoothly join the sloped machined surfaces.
    bevel_light=np.clip(.52-.16*nx+.23*ny,0,1)
    amber=np.stack([71+187*bevel_light,29+153*bevel_light,6+65*bevel_light**2],2)
    cobalt=np.stack([8+62*bevel_light**4,25+110*bevel_light,90+166*bevel_light],2)
    t=smooth((u*.64+v*.45+nx*.23-.39)/.16)
    bevel=(1-t[:,:,None])*amber+t[:,:,None]*cobalt
    spec=np.exp(-((d-1.8)/1.25)**2)*(.77+.18*ny)
    bevel=bevel*(1-spec[:,:,None])+np.array([255,232,177])*spec[:,:,None]
    cross=smooth((d-2.6)/5.5)[:,:,None];color=bevel*(1-cross)+center*cross
    # Photograph the liquid edged gold/cobalt strips from each original OS arm.
    # Separate donors for the two orientations avoid bending a straight bevel
    # around the corner of another letter. Each transfer stays near a real lip.
    profiles={'top':([442,451,468,485,502,527,548,573,594,604],[625,621,618,618,619,618,618,618,619,623]),
              'bottom':([384,399,422,451,483,509,529,548],[811,810,809,810,809,809,810,808])}
    # Source top edge has original amber left transitioning into sapphire right.
    for name,gate in [('top',np.maximum(0,ny)),('bottom',np.maximum(0,-ny))]:
        xx,edge=profiles[name];mapped=xx[0]+(xx[-1]-xx[0])*np.clip(.035+.93*u,0,1)
        outer=np.interp(mapped,xx,edge)
        sy=outer+d*(1 if name=='top' else -1)
        region=sample(ref,mapped,sy).astype(np.float32)
        # Original reflections include chrome-white. Suppress dark background.
        strength=smooth((region.max(2)-28)/64)*smooth((29-np.maximum(d,0))/11)*smooth((d+2)/3)*gate**.72
        color=color*(1-strength[:,:,None])+region*strength[:,:,None]
    # Map photographic left and right edge bands by normal, rather than
    # replacing vertical lips with a synthetic gold-to-blue gradient.
    for leftward,gate in [(True,np.maximum(0,nx)),(False,np.maximum(0,-nx))]:
        sy=644+v*144
        if leftward:
            outer=np.interp(sy,[644,650,660,680,700,720,740,760,779,788],[405,402,397,387,379,372,363,354,346,349])
        else:
            outer=np.interp(sy,[644,650,660,680,700,720,740,760,779,788],[633,633,630,622,615,606,597,588,579,574])
        reg=sample(ref,outer+(1 if leftward else -1)*d,sy).astype(np.float32)
        strength=smooth((reg.max(2)-26)/56)*gate**.8*smooth((19-d)/9)*smooth((d+.8)/2)
        color=color*(1-strength[:,:,None])+reg*strength[:,:,None]
    rim=smooth((d+5.7)/3.7)
    outerfade=smooth((d+1)/2)
    chrome=np.stack([13+41*bevel_light,13+30*bevel_light,19+25*bevel_light],2)
    color=color*outerfade[:,:,None]+chrome*(1-outerfade[:,:,None])
    return np.dstack([np.clip(color,0,255).astype('uint8'),np.rint(255*rim).astype('uint8')])


def original_glyph(top,ids,idx):
    glyph=top.copy()
    glyph[:,:,3]=np.where(ids==idx,glyph[:,:,3],0)
    # The hanging part will be placed and animated separately at the true lip.
    glyph[251:,:,3]=0
    l,t,r,b=Image.fromarray(glyph[:,:,3]).getbbox()
    return glyph[t:b,l:r].copy()


def word(ref,top,ids):
    # S is cut directly from OS, not redrawn; nominal body height is 200.
    captured=Image.fromarray(source_s(ref));h=200;sc=3
    s=captured.resize((round(captured.width*206/captured.height*sc),206*sc),Image.Resampling.LANCZOS)
    upper_t=original_glyph(top,ids,1);upper_c=original_glyph(top,ids,3)
    # Keep the original T itself down to its unambiguous bottom lip.
    true_t=Image.fromarray(upper_t).resize((round(upper_t.shape[1]*217*sc/upper_t.shape[0]),217*sc),Image.Resampling.LANCZOS)
    from ie_optics import finish_ie
    from su_optics import finish_su
    photos={"T":upper_t,"C":upper_c,"9":original_glyph(top,ids,4)}
    glyphs=[finish_su(s,photos,"S"),
            finish_su(Image.fromarray(make_glyph(ref,'U',202,h)),photos,'U'),
            finish_ie(Image.fromarray(make_glyph(ref,'I',66,h)),photos,'I'),
            true_t,
            finish_ie(Image.fromarray(make_glyph(ref,'E',191,h)),photos,'E')]
    # Pack slanted neighbors by their real scanline gap rather than overlapping
    # their bounding boxes. Preserve a clean optical gap between actual metals.
    masks=[np.asarray(g)[:,:,3]>80 for g in glyphs];ys=[5*sc,0,0,0,0]
    offs=[0]
    for i in range(1,5):
        requirements=[]
        for y in range(18*sc,190*sc,3):
            last=np.flatnonzero(masks[i-1][y-ys[i-1]]);nxt=np.flatnonzero(masks[i][y-ys[i]])
            if len(last) and len(nxt):requirements.append(last[-1]-nxt[0])
        offs.append(offs[-1]+int(np.percentile(requirements,98)+sc*8))
    hi=max(g.height+yy for g,yy in zip(glyphs,ys));wd=max(g.width+xx for g,xx in zip(glyphs,offs))
    out=Image.new('RGBA',(wd,hi));regions=np.zeros((hi,wd),np.uint8)
    for i,(g,xx,yy,mask) in enumerate(zip(glyphs,offs,ys,masks)):
        out.alpha_composite(g,(xx,yy));roi=regions[yy:yy+g.height,xx:xx+g.width];roi[np.asarray(g)[:,:,3]>0]=20+i
    return np.asarray(out),regions

