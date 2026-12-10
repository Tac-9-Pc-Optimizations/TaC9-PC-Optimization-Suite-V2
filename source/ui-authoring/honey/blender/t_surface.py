"""Transfer the original T's photographed shoulder and foot in smooth local charts."""
import cv2
import numpy as np
from PIL import Image


def smooth(x):
    t=np.clip(x,0,1)
    return t*t*(3-2*t)


def remap(image,x,y):
    return cv2.remap(image,x.astype('float32'),y.astype('float32'),cv2.INTER_CUBIC,borderMode=cv2.BORDER_CONSTANT)


def straighten(image):
    h,w=image.shape[:2]
    y,x=np.mgrid[:h,:w+int(np.ceil(h*.393))+1]
    return remap(image,x-.393*y,y)


def finish(layer,references,letter,photo_s=False,authored_pools=True):
    shape=np.array(layer);d=straighten(shape);r=straighten(references["T"])
    rgb=r[:,:,:3];h,w=d.shape[:2];y,x=np.mgrid[:h,:w]
    body=(d[:,:,3]>97)
    if photo_s:
        bright=((d[:,:,:3].max(2)>40)&body).astype('uint8')
        radius=max(3,int(h/251*5)//2*2+1)
        bright=cv2.morphologyEx(bright,cv2.MORPH_CLOSE,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(radius,radius)))
        paths=cv2.findContours(bright,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE)[0]
        material_mask=np.zeros_like(bright)
        cv2.drawContours(material_mask,[max(paths,key=cv2.contourArea)],-1,1,-1)
        body=material_mask.astype(bool)
    ys,xs=np.nonzero(body);x0,x1=xs.min(),xs.max();top,bottom=ys.min(),ys.max()
    H=bottom-top;W=x1-x0;unit=H/242
    v=np.clip((y-top)/H,0,1);u=np.clip((x-x0)/W,0,1)
    # A single continuous chart on real T silver, extending from its bright
    # head into the brushed upper stem. No segmented scan rows cross the face.
    face=remap(rgb,116+25*u-2*v,38+84*v+2.7*u).astype(float)
    # Smooth the enlarged exposure field and keep native-scale brushed detail.
    face=cv2.GaussianBlur(face,(0,0),3.1*unit)
    face=np.minimum(255,face+(255-face)*.07)
    material=face.copy()
    gate=body.astype(np.uint8)
    sd=(cv2.distanceTransform(gate,cv2.DIST_L2,5)-cv2.distanceTransform(1-gate,cv2.DIST_L2,5))/unit
    dy,dx=np.gradient(cv2.GaussianBlur(sd,(0,0),unit*2));nx,ny=dx*unit,dy*unit
    # Slim directional chamfer. Opposing directions have independent neutral
    # and cold rims; the wet head and foot below supply the broad convex detail.
    warm=smooth((.30+nx*.6+ny*.38-.30)/.59)
    shade=np.clip(.52+.34*nx+.29*ny,0,1)
    gold=np.stack([89+145*shade,41+121*shade,7+61*shade**2],2)
    blue=np.stack([9+37*shade,25+71*shade,67+114*shade],2)
    edge=gold*warm[:,:,None]+blue*(1-warm[:,:,None])
    glint=np.exp(-((sd-2.5)/1.25)**2)*(.17+.44*shade)
    edge=edge*(1-glint[:,:,None])+np.array([254,249,229])*glint[:,:,None]
    inner=smooth((sd-5.4)/9.5)
    material=edge*(1-inner[:,:,None])+material*inner[:,:,None]
    source=r.astype(float)
    chrom=source[:,:,:3].max(2)-source[:,:,:3].min(2)
    # Retain neutral glints *within* original colored droplets.
    wet=smooth((chrom-16)/58)*(r[:,:,3]/255)
    wet=cv2.GaussianBlur(cv2.dilate(wet,np.ones((4,4),np.uint8)),(0,0),1)
    high=np.flatnonzero(body[top:top+max(2,int(H*.10))].any(0))
    low=np.flatnonzero(body[bottom-max(2,int(H*.105)):bottom+1].any(0))
    narrow=min(1,W/(unit*142))
    # Sample the T's original shadowed-gold casing and deep sapphire rail.
    # Coordinates are on the actual photographed stem; the neutral face above
    # is retained inward of the bezel and on the foreground wet highlights.
    slim=W/H<.48
    def finish_chart(cold):
        table=np.empty((96,36,3),np.uint8)
        for j in range(96):
            yref=(177+int(j*.55)) if cold else (77+int(j*1.01))
            xlo,xhi=(131,170) if cold else (100,118)
            vals=rgb[yref-3:yref+4,xlo:xhi].reshape(-1,3).astype(float)
            if cold:valid=(vals[:,2]>1.38*vals[:,0])&(vals[:,2]>1.12*vals[:,1])&(vals[:,2]>90)
            else:valid=(vals[:,0]>1.5*vals[:,2])&(vals[:,0]>82)&(vals[:,0]>1.12*vals[:,1])
            pool=vals[valid]
            if not len(pool):
                pool=np.array([[20,58,175],[25,104,221]]) if cold else np.array([[115,65,8],[166,100,21]])
            lumin=pool@np.array([.2126,.7152,.0722])
            for k in range(36):table[j,k]=pool[np.argmin(abs(lumin-(38+k*4.4)))]
        return cv2.GaussianBlur(table,(3,3),.7)
    strength=np.clip(.53+.24*nx+.22*ny,0,1)
    ev=62+24*strength+75*np.exp(-((sd-5.3)/2.1)**2)+25*smooth((sd-10)/8)
    amber=remap(finish_chart(False),np.clip((ev-38)/4.4,.2,34.7),1+92*v).astype(float)
    cev=52+24*u+64*np.exp(-((sd-5)/2.3)**2)+18*smooth((sd-11)/6)
    cobalt=remap(finish_chart(True),np.clip((cev-38)/4.4,.2,34.7),1+92*v).astype(float)
    footer=smooth((v-.42)/.28)*smooth((.56-.31*nx-.39*ny+.19*u)/.68)
    if slim:footer*=.36
    metal=amber*(1-footer[:,:,None])+cobalt*footer[:,:,None]
    hull=np.zeros_like(gate)
    cv2.fillConvexPoly(hull,cv2.convexHull(np.column_stack([xs,ys]).astype(np.int32)),1)
    hull_d=cv2.distanceTransform(hull,cv2.DIST_L2,5)/unit
    innercut=smooth((hull_d-sd-13)/13)
    spanlimit=(8 if slim else 12)
    taper=6 if slim else 7
    outside=(1-smooth((sd-spanlimit)/taper))*(.93-.61*innercut)
    # A thin native reflection cleanly defines the inner edge of the machined
    # face. Only its original highlight exposures cross the bright surface.
    cut=np.exp(-((sd-(spanlimit+1.5))/1.55)**2)*(.09+.25*strength)*(1-innercut*.65)
    metal=metal*(1-cut[:,:,None])+np.array([244,216,154])*cut[:,:,None]
    material=material*(1-outside[:,:,None])+metal*outside[:,:,None]
    deep=smooth((v-.51)/.26)*smooth((.65-.34*nx-.56*ny+.19*u)/.70)
    if slim:deep*=.15
    span=10 if slim else 25
    stain=deep*(1-smooth((sd-span*.34)/(span*.68)))*smooth((sd-6)/7)*.84
    hue=remap(rgb,159-3.2*np.sin(u*2)-np.minimum(19,np.maximum(0,sd))*.65,192+17*v+5*u).astype(float)
    hue=hue*.65+cobalt*.35
    stain*=1-innercut*.65
    material=material*(1-stain[:,:,None])+hue*stain[:,:,None]
    # Each isolated piece of the source photograph has one run or pooling
    # junction. The stations specify its actual attachment to this glyph's
    # boundary, scale along/across the enamel and orientation about the lip.
    # The choices are authored once, so both faces and the icon match.
    # donor, donor contact, destination sought contact, target inward normal,
    # x/y scale, angle, photographic pool center and extent.
    design={
        'S':[
            ('9',(258,49),(.94,.14),(-1,.20),(.95,.82),-12,(234,42),(52,53)),
            ('C',(232,240),(.13,.95),(.52,-1),(-1.04,.86),9,(227,219),(44,39)),
            ('T',(52,25),(.24,.08),(.55,1),(.65,.48),-8,(59,27),(49,32))],
        'U':[
            ('T',(43,21),(.80,.06),(.45,1),(-.93,.93),5,(58,35),(54,68)),
            ('9',(246,228),(.68,.93),(-.30,-1),(1.15,1.02),-26,(236,198),(45,62)),
            ('C',(109,226),(.14,.91),(.65,-1),(.66,.66),13,(119,230),(38,28))],
        'I':[
            ('C',(83,69),(.075,.43),(1,0),(.75,1.40),-4,(90,83),(21,56)),
            ('T',(129,15),(.53,.02),(0,1),(.54,.67),4,(113,20),(54,23)),
            ('C',(231,243),(.62,.97),(-.30,-1),(.44,.42),11,(227,224),(41,38))],
        'E':[
            ('C',(141,15),(.43,.035),(0,1),(1.12,.70),2,(133,23),(59,28)),
            ('C',(238,233),(.82,.62),(-.40,-1),(1.09,.79),-13,(223,218),(44,36)),
            ('9',(239,230),(.67,.94),(-.34,-1),(.70,.51),14,(235,216),(43,43))]}
    candidates=(sd>=.5)&(sd<=2.05)
    iy,ix=np.nonzero(candidates)
    photos={k:straighten(img) for k,img in references.items()}
    hues={'S':('gold','blue','gold'),'U':('gold','blue','gold'),'I':('blue','gold','blue'),'E':('gold','blue','blue')}
    for seq,(source_name,(su,sv),(tx,ty),(inx,iny),(scale_x,scale_y),deg,(cx,cy),(wx,wy)) in enumerate(design[letter] if authored_pools else []):
        image=photos[source_name];rgb_src=image[:,:,:3];orig=image.astype(float)
        optical_chroma=orig[:,:,:3].max(2)-orig[:,:,:3].min(2)
        src_wet=smooth((optical_chroma-20)/65)*(image[:,:,3]/255)
        src_wet=cv2.GaussianBlur(cv2.dilate(src_wet,np.ones((3,3),np.uint8)),(0,0),1.20)
        g=((image[:,:,3]>65)&(rgb_src.max(2)>35)).astype('uint8')
        rim_distance=cv2.distanceTransform(g,cv2.DIST_L2,5)
        # Find the real shoulder/elbow/inner bar at the requested station.
        align=(nx[iy,ix]*inx+ny[iy,ix]*iny)/np.hypot(inx,iny)
        cost=((ix-(x0+tx*W))/H)**2+((iy-(top+ty*H))/H)**2+.003*(1-np.clip(align,-1,1))**2
        chosen=int(np.argmin(cost))
        X=x-ix[chosen];Y=y-iy[chosen]
        # Register the true donor contour to the selected destination contour.
        # Material travels along the etched tangent and penetrates the metal
        # along its inward normal; no rectangular ends cross the white face.
        gy0,gx0=np.gradient(cv2.GaussianBlur(rim_distance,(0,0),2.5))
        cy0,cx0=np.nonzero((rim_distance>=1)&(rim_distance<=3))
        aim=np.array([cx-su,cy-sv],dtype=float);aim/=max(1,np.linalg.norm(aim))
        orient=gx0[cy0,cx0]*aim[0]+gy0[cy0,cx0]*aim[1]
        ecost=(cx0-su)**2+(cy0-sv)**2+67*(1-np.clip(orient,-1,1))**2
        near=int(np.argmin(ecost))
        su,sv=int(cx0[near]),int(cy0[near])
        nq=np.array([gx0[sv,su],gy0[sv,su]],dtype=float);nq/=max(.00001,np.linalg.norm(nq))
        nd=np.array([nx[iy[chosen],ix[chosen]],ny[iy[chosen],ix[chosen]]]);nd/=max(.00001,np.linalg.norm(nd))
        along=nd[1]*X-nd[0]*Y;inward=nd[0]*X+nd[1]*Y
        theta=np.deg2rad(deg*.28)
        tangent=(along*np.cos(theta)+inward*np.sin(theta))/(unit*scale_x*1.12)
        normal=(-along*np.sin(theta)+inward*np.cos(theta))/(unit*scale_y*1.14)
        # Center the actual colored reservoir, as opposed to the middle of
        # its rectangular photo crop, just inside the metallic surface.
        v0,u0=np.mgrid[:image.shape[0],:image.shape[1]]
        profile=np.exp(-2.7*(((u0-cx)/wx)**2+((v0-cy)/wy)**2))
        isblue=hues[letter][seq]=='blue'
        spectral=(orig[:,:,2]-orig[:,:,0]) if isblue else (orig[:,:,0]-orig[:,:,2])
        mass=profile*smooth((spectral-25)/65)*(image[:,:,3]/255)
        if mass.sum()>0:
            du=(u0*mass).sum()/mass.sum()-su;dv=(v0*mass).sum()/mass.sum()-sv
            drift=np.clip((du*nq[0]+dv*nq[1])-3.5, -13,13)*.76
            follow=np.clip(du*nq[1]-dv*nq[0],-15,15)*.42
            su+=nq[0]*drift+nq[1]*follow;sv+=nq[1]*drift-nq[0]*follow
        sx=su+nq[1]*tangent+nq[0]*normal;sy=sv-nq[0]*tangent+nq[1]*normal
        patch=remap(rgb_src,sx,sy).astype(float);ow=remap(src_wet,sx,sy)
        valid=remap(image[:,:,3],sx,sy)/255;rr=np.sqrt(((sx-cx)/wx)**2+((sy-cy)/wy)**2)
        window=1-smooth((rr-.64)/.43)
        internal=smooth((sd-3)/8);soften=(1-internal)+internal*smooth((remap(rim_distance,sx,sy)-.1)/5.0)
        cov=window*valid*(.065+.935*ow)*smooth((patch.max(2)-27)/63)*soften
        material=material*(1-cov[:,:,None])+patch*cov[:,:,None]
    # Use the T's own slim, real side rails and horizontal cut undercuts
    # around each new surface. They merge into the large shoulder/foot fields.
    rail=(1-smooth((sd-3)/8))*smooth((sd+.3)/2)
    for gate,sx,sy in [(np.maximum(0,nx),105+sd*.90,91+v*78),
                       (np.maximum(0,-nx),166-sd*.90,95+v*79),
                       (np.maximum(0,ny),45+149*u,10+sd*1.05),
                       (np.maximum(0,-ny),107+52*u,246-sd*.90)]:
        cc=remap(rgb,sx,sy).astype(float)
        ww=rail*gate**1.6*smooth((cc.max(2)-29)/62)*(.24+.64*remap(wet,sx,sy))
        material=material*(1-ww[:,:,None])+cc*ww[:,:,None]
    # Genuine recesses of S are transparent black plate, including its narrow
    # opposing openings. Preserve these and the external cast shadow exactly.
    old=d[:,:,:3].astype(float)
    support=smooth((sd+2.25)/2.3)
    rgba=np.dstack([np.clip(old*(1-support[:,:,None])+material*support[:,:,None],0,255).astype('uint8'),d[:,:,3]])
    hh,ww=shape.shape[:2];oy,ox=np.mgrid[:hh,:ww]
    out=remap(rgba,ox+.393*oy,oy);out[:,:,3]=shape[:,:,3]
    return Image.fromarray(out)

