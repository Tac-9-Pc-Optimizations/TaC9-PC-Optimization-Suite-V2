"""Bend complete original T honey pools onto I and E, including neutral glints and dark pockets."""
import cv2
import numpy as np
from PIL import Image
from t_surface import finish,remap,straighten,smooth


# Native coordinates on the true T after undoing its 0.393 rake. The color
# under these outlines is sampled in full; no brightness/chroma key is used.
GOLD=[
    (39,8),(60,6),(92,7),(117,7),(146,6),(162,9),(160,16),(141,20),
    (110,22),(96,24),(86,30),(82,41),(74,45),(65,45),(61,42),(57,49),
    (57,55),(61,61),(66,63),(78,64),(76,68),(67,73),(66,80),(70,90),
    (76,99),(77,105),(74,110),(67,111),(63,108),(60,100),(58,89),
    (54,80),(48,77),(42,81),(37,79),(34,73),(32,63),(33,49),(34,33)]
BLUE=[
    (107,198),(111,194),(115,203),(118,211),(124,214),(130,207),
    (133,199),(139,191),(144,186),(148,178),(153,168),(157,159),
    (159,150),(162,144),(165,145),(168,154),(169,166),(170,183),
    (169,195),(172,207),(170,219),(170,231),(167,236),(158,236),
    (153,231),(145,230),(136,229),(127,231),(120,235),(113,241),
    (106,241),(105,237),(108,228),(108,224),(104,218),(104,209)]
BLUE_CROWN=[(150,10),(174,7),(191,7),(210,5),(226,10),(223,19),
    (217,28),(214,39),(214,50),(211,61),(207,67),(210,76),(217,84),(217,91),
    (209,95),(203,93),(200,86),(199,78),(195,71),(190,66),(184,64),(179,60),
    (190,55),(197,50),(200,44),(199,36),(195,31),(183,26),(174,24),(161,20)]


def envelope(image,outline):
    h,w=image.shape[:2];m=np.zeros((h*3,w*3),np.uint8)
    cv2.fillPoly(m,[np.asarray(outline,np.int32)*3],255,cv2.LINE_AA)
    a=cv2.resize(m.astype('float32')/255,(w,h),interpolation=cv2.INTER_AREA)
    a=cv2.GaussianBlur(a,(3,3),.48)*(image[:,:,3]/255)
    return a


def finish_ie(layer,photos,letter):
    shape=np.asarray(layer)
    # Reuse the established machined rim and authentic brushed face, and give
    # only these two letters new hand-registered photo envelopes.
    base=finish(layer,photos,letter,authored_pools=False)
    d=straighten(np.asarray(base));original=straighten(photos['T'])
    h,w=d.shape[:2];y,x=np.mgrid[:h,:w];active=d[:,:,3]>115
    yy,xx=np.nonzero(active);x0,x1=xx.min(),xx.max();y0,y1=yy.min(),yy.max()
    W=x1-x0;H=y1-y0;u=(x-x0)/W;v=(y-y0)/H
    unit=H/242
    metal=d[:,:,:3].astype(float)
    mats={'gold':envelope(original,GOLD),'blue':envelope(original,BLUE),'head':envelope(original,BLUE_CROWN)}

    def lay(which,sx,sy,coverage=1):
        nonlocal metal
        matte=mats[which]
        a=np.clip(remap(matte,sx,sy),0,1)
        # Premultiplied filtering keeps the silver and molten-silver specular
        # samples together right to the antialiased optical boundary.
        pigment=remap(original[:,:,:3].astype('float32')*matte[:,:,None],sx,sy)
        radiance=np.clip(pigment/np.maximum(a[:,:,None],1e-5),0,255)
        opacity=np.clip(a*coverage,0,1)
        metal=metal*(1-opacity[:,:,None])+radiance*opacity[:,:,None]

    if letter=='I':
        # A long, narrow pool follows the I stem. It is the true T's climbing
        # foot mirrored onto the left edge; preserve its dark fork and twin
        # white highlights, including the pinched transition to bare metal.
        sx=171.0-68*np.clip(u,0,1)+2.3*np.sin(v*np.pi)
        sy=53+188*v
        lay('blue',sx,sy)
        # Wrap the rounded gold crest at the upper-right corner. At its inner
        # edge the same folded liquid trails down the side of this narrow stroke.
        sx=38+(1-u)*75
        sy=8+v*378-.029*(1-u)*15
        lay('gold',sx,sy)
    else:
        # A long amber ridge rolls around the outer end of E's upper arm.
        # The stretched neck and crown rotate together around that corner.
        sy=8+v*268
        sx=38+(1-u)*161+.08*(sy-29)
        lay('gold',sx,sy,1-smooth((v-.35)/.14))
        # Rotate the branched sapphire T foot onto the UNDERSIDE of the middle
        # arm. The broad bulb, inner blue shadow and luminous caustic line
        # remain contiguous in the long horizontal reflection.
        sx=105+(v-.35)/.255*64
        sy=133+(u-.27)/.71*107
        lay('blue',sx,sy,smooth((u-.24)/.09))
        # A smaller cobalt run at E's heel feeds its existing falling tip.
        # This is the original upper-right blue crown, rather than a duplicate
        # of the mid-arm T-foot silhouette.
        sx=189+(u-.63)/.22*32
        sy=17+(v-.84)/.17*75
        lay('head',sx,sy,smooth((v-.78)/.07))
    hh,ww=shape.shape[:2];oy,ox=np.mgrid[:hh,:ww]
    rgba=np.dstack([np.clip(metal,0,255).astype('uint8'),d[:,:,3]])
    result=remap(rgba,ox+.393*oy,oy);result[:,:,3]=shape[:,:,3]
    return Image.fromarray(result)

