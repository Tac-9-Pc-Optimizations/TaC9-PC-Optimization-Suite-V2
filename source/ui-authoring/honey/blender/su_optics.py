"""Photographic liquid and polished metal for the S and U of SUITE."""
import cv2
import numpy as np
from PIL import Image
from t_surface import finish, remap, straighten


def _smooth(t):
    t=np.clip(t,0,1)
    return t*t*(3-2*t)


def _photographic_s(layer, donors):
    # 506 × 309 study of the native OS S. Trace its *dry blue face*, so the
    # original swollen sapphire, gold, black creases and white Fresnel glints
    # all survive as photographed. Both opposing cutouts stay open.
    p=np.array([
      (97,125),(103,102),(110,89),(117,78),(127,73),(134,75),(141,83),
      (145,98),(142,110),(140,120),(143,131),(153,137),(163,134),
      (169,124),(170,114),(165,100),(164,89),(169,75),(177,64),(187,61),
      (194,54),(201,49),(213,38),(227,37),(239,31),(247,30),(252,35),
      (258,35),(268,28),(280,24),(293,24),(301,19),(316,18),(362,17),
      (375,23),(392,26),(396,34),(403,40),(418,41),(422,49),(412,59),
      (391,65),(374,70),(365,73),(293,72),(240,72),(228,75),(223,80),
      (216,108),(222,119),(299,119),(311,123),(323,126),(341,128),
      (349,138),(354,144),(362,147),(373,143),(381,146),(387,154),
      (390,165),(391,177),(388,189),(387,198),(391,208),(396,215),
      (392,225),(385,236),(369,243),(352,247),(343,255),(330,260),
      (309,267),(293,268),(287,272),(272,272),(254,275),(245,280),
      (194,280),(181,279),(173,275),(155,276),(145,273),(129,269),
      (120,263),(118,253),(123,246),(132,243),(143,243),(150,237),
      (160,237),(169,231),(182,232),(188,227),(276,227),(286,226),
      (291,220),(305,183),(303,179),(188,179),(170,177),(149,177),
      (136,173),(121,163),(111,153),(101,142)],dtype=np.float32)
    a=np.array(layer)
    h,w=a.shape[:2]
    factor=h/309.
    m=np.zeros((h,w),np.uint8)
    cv2.fillPoly(m,[np.rint(p*[w/506.,factor]*16).astype(np.int32)],255,
                 lineType=cv2.LINE_AA,shift=4)
    # Feather only the boundary. Whites and blacks inside native wet areas
    # are integral parts of the photo and are never keyed by brightness.
    mix=cv2.GaussianBlur(m,(0,0),factor*2.3).astype(np.float32)/255.
    yy,xx=np.indices((h,w),dtype=np.float32)
    u=xx/w;v=yy/h
    donor=straighten(donors["T"])[:,:,:3]
    steel=remap(donor,116+25*u-2*v,38+84*v+2.7*u).astype(np.float32)
    rgb=a[:,:,:3].astype(np.float32)
    orig_l=np.mean(rgb,axis=2)
    grain=orig_l-cv2.GaussianBlur(orig_l,(0,0),factor*1.5)
    # The original camera grain and contact shadows lie under the new white
    # face while physically separate pools retain their native spectral color.
    shade=np.clip(.91+.0011*(orig_l-65),.74,1.08)
    pearl=np.clip(steel*shade[...,None]+np.clip(grain,-13,13)[...,None]*.6,0,255)
    a[:,:,:3]=np.clip(np.rint(mix[...,None]*pearl+(1-mix[...,None])*rgb),0,255)
    return Image.fromarray(a)


def _warp_map(shape, pairs):
    """Thin-plate inverse map. Match continuous arms, bowl and both corners."""
    h,w=shape
    target=np.array([p[:2] for p in pairs],float)/200
    src=np.array([p[2:] for p in pairs],float)
    dist=np.sum((target[:,None]-target[None,:])**2,2)
    def radial(d):
        return d*np.log(np.maximum(d,1.e-12))
    n=len(pairs)
    aff=np.c_[np.ones(n),target]
    system=np.block([[radial(dist)+np.eye(n)*8.e-5,aff],[aff.T,np.zeros((3,3))]])
    weights=np.linalg.solve(system,np.r_[src,np.zeros((3,2))])
    # The upright outline is authored in its 202 × 200 design grid at 3×.
    # The extra deskewed canvas is translated by the italic rake and padding.
    sy,sx=np.mgrid[:96,:144]
    xdesign=sx*(w-1)/143/3-(.39*200+9*1.393)
    ydesign=sy*(h-1)/95/3-9
    points=np.stack([xdesign.ravel()/200,ydesign.ravel()/200],axis=1)
    d=np.sum((points[:,None]-target[None,:])**2,2)
    xy=np.c_[radial(d),np.ones(len(points)),points]@weights
    xy=xy.reshape(96,144,2).astype(np.float32)
    return cv2.resize(xy,(w,h),interpolation=cv2.INTER_CUBIC)


def _photographic_u(layer, donors):
    # An upright TaC9 C turned on its side is already the continuous U-shaped
    # metal casting. Match its photographed arms and full lower basin to the
    # approved U outline; white face and wet perimeter travel in one chart.
    b=np.array(layer)
    base=straighten(np.array(finish(layer,donors,"U")))
    cc=cv2.rotate(straighten(donors["C"]),cv2.ROTATE_90_COUNTERCLOCKWISE)
    x0,y0,x1,y1=Image.fromarray(cc[:,:,3]).getbbox()
    photo=cc[y0:y1,x0:x1]
    pairs=[
        (-4,-4,3,33),(0,0,9,40),(17,0,19,40),(40,0,40,48),
        (62,0,61,51),(62,20,67,69),(62,60,65,95),(62,104,63,119),
        (62,134,65,132),(71,143,72,136),(98,143,119,134),
        (131,143,184,131),(140,134,190,125),(140,90,191,89),
        (140,45,191,57),(140,0,192,14),(162,0,209,17),(183,0,227,19),
        (202,0,245,20),(205,0,251,17),(202,40,246,48),(202,90,247,88),
        (202,135,247,122),(202,157,245,148),(185,181,230,166),
        (170,195,210,181),(155,200,188,184),(110,200,141,185),
        (63,200,94,185),(32,200,38,190),(15,185,21,180),
        (0,167,9,165),(0,135,7,141),(0,94,6,112),(0,45,8,78),
        (24,52,30,83),(39,101,43,115),(25,151,31,152),
        (44,174,52,166),(111,170,133,157),(165,164,208,146),
        (171,93,219,89),(175,28,220,39)]
    coords=_warp_map(base.shape[:2],pairs)
    mapped=remap(photo,coords[:,:,0],coords[:,:,1])
    # Native alpha carries the physical silhouette including the dark undercut,
    # so a white highlight inside the sapphire remains perfectly opaque.
    weight=mapped[:,:,3:4].astype(np.float32)/255
    base[:,:,:3]=np.rint(weight*mapped[:,:,:3]+(1-weight)*base[:,:,:3])
    h,w=b.shape[:2];yy,xx=np.mgrid[:h,:w]
    out=remap(base,xx+.393*yy,yy)
    out[:,:,3]=b[:,:,3]
    return Image.fromarray(out)


def finish_su(image, donor_photos, letter):
    if letter=="S":
        return _photographic_s(image,donor_photos)
    if letter=="U":
        return _photographic_u(image,donor_photos)
    raise ValueError(f"Unsupported SU optical pass: {letter}")
