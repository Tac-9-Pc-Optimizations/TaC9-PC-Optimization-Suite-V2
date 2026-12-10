"""Bake the real TaC9 wordmark atlas. Requires Python, Pillow, NumPy and OpenCV."""
import hashlib
import json
from pathlib import Path
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE=Path(__file__).resolve().parent
ASSETS=HERE.parent/"assets"
SIZE=4096



def smooth(v):
    t=np.clip(v,0,1)
    return t*t*(3-2*t)


def original_upper():
    reference=np.asarray(Image.open(ASSETS/"globe-emblem-honey-centered.png").convert("RGB"))
    # Use the supplied globe's actual photographic lettering and honey skirts.
    # A narrow split above the gold horizontal divider keeps it out of the logo.
    cut=reference[301:594,128:1138].copy();bright=cut.max(2)
    faces=(bright>115).astype(np.uint8)
    faces[:4,:32]=0
    faces[-13:,430:547]=0
    count,components,stats,_=cv2.connectedComponentsWithStats(faces,8)
    ids=sorted([n for n in range(1,count) if stats[n,4]>3500],key=lambda n:stats[n,0])
    assert len(ids)==7,[(stats[n,:].tolist()) for n in ids]
    painted=np.isin(components,ids)
    distance,nearest=cv2.distanceTransformWithLabels((~painted).astype(np.uint8),cv2.DIST_L2,5,labelType=cv2.DIST_LABEL_CCOMP)
    mapping=np.zeros(nearest.max()+1,np.uint8)
    for i,n in enumerate(ids):mapping[nearest[components==n][0]]=i+1
    owners=mapping[nearest]
    index=np.array([0,1,2,3,11,12,13,4],dtype=np.uint8)[owners]
    coverage=smooth((9-distance)/4)*smooth((bright.astype(float)-14)/30)
    # The T touches an ornamental bolt across the original rim. Its upper
    # cap is horizontal and stops before that bolt bends upward.
    yy,xx=np.indices(bright.shape);coverage[(yy<4)&(xx<100)]=0
    top=np.dstack([cut,np.rint(255*coverage).astype(np.uint8)])
    return top,index


def letter_contacts(art,code,top,placement,lower_rect):
    # Use the original photographed beads on SUITE. The original upper logo's
    # photographic honey is untouched; the lettering does not use cell textures.
    reference=np.asarray(Image.open(ASSETS/"globe-emblem-honey-centered.png").convert("RGB"))
    old_beads=json.loads((ASSETS/"globe-honey-regions.json").read_text())['regions']
    contacts=[];outlets=[]
    tx,ty,tw,th=placement
    cx,cy,cx1,cy1=Image.fromarray(top[:,:,3]).point(lambda v:255 if v>4 else 0).getbbox()
    def register(region,mapper,glyph,parent):
        x0,y0,w,h=region['rect'];root=mapper(*region['root'])
        rows=[]
        for j,span in enumerate(region['spans']):
            if span is None:continue
            left,v=mapper(x0+span[0],y0+j);right,_=mapper(x0+span[1]+1,y0+j)
            rows.append([round(v,7),round(left,7),round(right,7)])
        left,v0=mapper(x0,y0);right,v1=mapper(x0+w,y0+h)
        outlets.append({'glyph':glyph,'parentIndex':parent,'color':region['color'],'rootUV':[round(t,7) for t in root],'tipV':rows[-1][0],'rectUV':[round(t,7) for t in [left,v0,right,v1]],'rowsUV':rows})
    for region,(glyph,parent) in zip(old_beads[:10],[('T',0),('a',1),('a',1),('C',2),('C',2),('hyphen-left',-1),('underscore',-1),('hyphen-right',-1),('9',3),('9',3)]):
        register(region,lambda x,y:((tx+(x-128-cx)*tw/(cx1-cx))/SIZE,(ty+(y-301-cy)*th/(cy1-cy))/SIZE),glyph,parent)
    # Registered photographed overhangs are fixed relative to the lower word.
    # Their motion must follow typesetting even when the enamel changes.
    from letter_joins import LIP_OFFSETS,composite_pendant
    for rg in [1,2,3,11,12,13,4,20,21,22,23,24]:
        region=code==rg
        if rg>=20:region&=(art[:,:,:3].max(2)>85)&(art[:,:,3]>155)
        yy,xx=np.nonzero(region)
        lo,hi=xx.min(),xx.max()
        bottom=np.full(hi-lo+1,-1,np.int32);np.maximum.at(bottom,xx-lo,yy)
        ok=np.flatnonzero(bottom>0)
        bottom=np.interp(np.arange(len(bottom)),ok,bottom[ok])
        picks=[]
        rank=bottom-.045*np.abs(np.arange(len(bottom))-(hi-lo)/2)
        if rg in [20,21,22,24]:
            # Select the true wet lip in the final authored photograph.
            # The per-letter timing/color identity is stable in both players.
            isblue=rg in [20,22,24]
            height=max(1,yy.max()-yy.min())
            for j in ok:
                px=lo+j;py=int(bottom[j]);top_row=max(0,py-round(height*.051))
                box=art[top_row:py+1,max(0,px-5):px+6].astype(float)
                active=(box[:,:,3]>100)
                delta=box[:,:,2]-box[:,:,0] if isblue else box[:,:,0]-box[:,:,2]
                level=np.mean(np.clip((delta-18)/135,0,1)*active)
                rank[j]+=height*.44*level
                if py<yy.min()+.71*height:rank[j]-=height
        for k in sorted(ok,key=lambda j:rank[j],reverse=True):
            if any(abs(k-p)<max(56,(hi-lo)*.31) for p in picks):continue
            margin=round((hi-lo)*(.10 if rg!=23 else .16)) if rg>=20 else 7
            if k<margin or k>len(bottom)-1-margin:continue
            px=int(lo+k);py=int(bottom[k])
            below=code[py+10:min(SIZE,py+64),px]
            if np.any((below!=0)&(below!=rg)):continue
            picks.append(k)
            patch=art[max(0,py-25):py+1,max(0,px-7):px+8].astype(np.float32)
            color=int(patch[:,:,2].mean()>patch[:,:,0].mean())
            if rg>=20:color=[1,0,1,0,1][rg-20]
            if rg>=20:
                # Copy the actual photographed pendant, masked by its measured
                # scanline boundary. It joins the lower face above its shadow.
                lo_py=max(0,py-90);column=art[lo_py:py+1,px,:3].max(1)
                shiny=np.flatnonzero((column>68)&(art[lo_py:py+1,px,3]>155))
                if len(shiny):py=lo_py+int(shiny[-1])-4
                item=old_beads[[0,2][color]];ax,ay,aw,ah=item['rect']
                stamp=np.zeros((ah,aw,4),np.uint8);stamp[:,:,:3]=reference[ay:ay+ah,ax:ax+aw]
                for j,span in enumerate(item['spans']):
                    if span is not None:stamp[j,span[0]:span[1]+1,3]=255
                nw=100 if rg%2==0 else 85;nh=round(ah*nw/aw)
                droplet=np.array(Image.fromarray(stamp).resize((nw,nh),Image.Resampling.LANCZOS))
                offset_x,offset_y=LIP_OFFSETS[rg-20]
                lx=lower_rect[0]+offset_x
                ty=lower_rect[1]+offset_y
                px=lx+nw//2
                py=ty+24
                a=droplet[:,:,3].astype(np.float32)/255;out=art[ty:ty+nh,lx:lx+nw]
                composite_pendant(out,droplet)
                code[ty:ty+nh,lx:lx+nw][a>.12]=rg
                register(item,lambda x,y:((lx+(x-ax)*nw/aw)/SIZE,(ty+(y-ay)*nh/ah)/SIZE),"SUITE"[rg-20],-1)
            radius=.019 if len(picks)==1 else .013
            blocked=np.flatnonzero((code[py+1:,px]!=0)&(code[py+1:,px]!=rg))
            clearance=round((int(blocked[0])+1)/SIZE,6) if len(blocked) else None
            contacts.append([round(px/SIZE,6),round(py/SIZE,6),color,radius,rg-1 if rg<=4 else -1,clearance])
            if len(picks)>=(2 if rg in [1,2,3,4] else 1):break
    assert len(outlets)==15,[item['glyph'] for item in outlets]
    return contacts,outlets


def place_source(out,code,original,regions,width,cy):
    bounds=Image.fromarray(original[:,:,3]).point(lambda a:255 if a>4 else 0).getbbox()
    x0,y0,x1,y1=bounds
    data=original[y0:y1,x0:x1];regions=regions[y0:y1,x0:x1]
    sw,sh=round(SIZE*width),round((y1-y0)/(x1-x0)*SIZE*width)
    tx,ty=round((SIZE-sw)/2),round(cy*SIZE-sh/2)
    # Shape reconstruction goes from the original alpha contours directly to
    # the 4K canvas. Small engraved features in the actual photograph stay put.
    coverage=data[:,:,3]
    opaque=(coverage>130).astype(np.uint8)
    sdf=cv2.distanceTransform(opaque,cv2.DIST_L2,5)-cv2.distanceTransform(1-opaque,cv2.DIST_L2,5)
    dist=cv2.resize(sdf,(sw,sh),interpolation=cv2.INTER_CUBIC)
    edge=np.clip((dist*sw/(x1-x0))+.5,0,1)
    large=np.array(Image.fromarray(data).resize((sw,sh),Image.Resampling.LANCZOS))
    large[:,:,3]=np.round(edge*255)
    # Moderate unsharp masking only on real metal; do not recolor the approved art.
    colors=large[:,:,:3].copy()
    detail=cv2.GaussianBlur(colors,(0,0),max(1,sw/(x1-x0)*.38))
    large[:,:,:3]=cv2.addWeighted(colors,1.34,detail,-.34,0)
    cropped=out[ty:ty+sh,tx:tx+sw];cropped[:]=large
    rc=cv2.resize(regions,(sw,sh),interpolation=cv2.INTER_NEAREST)
    code[ty:ty+sh,tx:tx+sw]=np.where(edge>.05,rc,0)
    return tx,ty,sw,sh



def build():
    native=Image.open(ASSETS/'globe-emblem-honey-centered.png').convert('RGB')
    n=native.width;reference=np.asarray(native);assert native.size==(1254,1254)
    clean_path=HERE/'registered-plate.png';mask_path=HERE/'registered-plate-mask.png'
    blank=np.asarray(Image.open(clean_path).convert('RGB'));native_mask=np.asarray(Image.open(mask_path).convert('L'))
    assert blank.shape==reference.shape and not np.any(blank[:607]!=reference[:607])
    assert not np.any(np.any(blank!=reference,axis=2)&(native_mask==0))
    # Recess the original second rule behind SUITE. Its ends remain photographed
    # on the plate; the centered highlight cannot cut across the U's aperture.
    yy,xx=np.mgrid[:n,:n]
    fade=smooth((xx-152)/72)*smooth((1100-xx)/72)
    rule=fade*smooth((yy-802)/11)*smooth((856-yy)/12)
    interp=smooth((yy-805)/45)
    metal=blank[803:804].astype(float)*(1-interp[:,:,None])+blank[853:854].astype(float)*interp[:,:,None]
    blank=np.rint(blank*(1-rule[:,:,None])+metal*rule[:,:,None]).astype(np.uint8)
    native_mask=np.maximum(native_mask,(rule>0).astype(np.uint8)*255)
    enlarged=Image.Resampling.LANCZOS
    original4096=np.array(native.resize((SIZE,SIZE),enlarged))
    base=np.array(Image.fromarray(blank).resize((SIZE,SIZE),enlarged))
    base[:round(SIZE*607/n)]=original4096[:round(SIZE*607/n)]
    art=np.zeros((SIZE,SIZE,4),np.uint8);code=np.zeros((SIZE,SIZE),np.uint8)
    top,index=original_upper()
    # The upper artwork is never resampled independently. The exact original
    # pixels provide the texture across the entire top half in the final bake.
    bounds=Image.fromarray(top[:,:,3]).point(lambda a:255 if a>4 else 0).getbbox()
    a,b,c,e=bounds;n=1254
    left,up,right,bottom=[round(v*SIZE/n) for v in (a+128,b+301,c+128,e+301)]
    rect0=(left,up,right-left,bottom-up)
    top_coverage=np.zeros((n,n),np.uint8);top_coverage[301:594,128:1138]=top[:,:,3]
    top_codes=np.zeros((n,n),np.uint8);top_codes[301:594,128:1138]=index
    upper_alpha=np.asarray(Image.fromarray(top_coverage).resize((SIZE,SIZE),enlarged))
    upper_code=cv2.resize(top_codes,(SIZE,SIZE),interpolation=cv2.INTER_NEAREST)
    art[:,:,3]=upper_alpha
    art[:,:,:3]=original4096
    code[upper_alpha>8]=upper_code[upper_alpha>8]
    # Align SUITE just below the original gold divider and its photographed flare.
    from original_suite_word import word
    su,regions=word(reference,top,index)
    rect1=place_source(art,code,su,regions,.694,852/n - 490/SIZE)
    from letter_joins import inlay_shoulders
    originals=json.loads((ASSETS/'globe-honey-regions.json').read_text())['regions']
    inlay_shoulders(art,rect1,reference,originals)
    x,y,w,h=rect1
    Image.fromarray(art[y:y+h,x:x+w]).save(ASSETS/'globe-suite-drip-underlay.png',compress_level=7)
    beads,outlets=letter_contacts(art,code,top,rect0,rect1)
    # Original upper drop spans use source UV directly without accumulated
    # rounded crop error during registration.
    regions=json.loads((ASSETS/'globe-honey-regions.json').read_text())['regions']
    for out,reg in zip(outlets[:10],regions[:10]):
        x0,y0,ww,hh=reg['rect'];rx,ry=reg['root']
        out['rootUV']=[rx/n,ry/n];out['rectUV']=[x0/n,y0/n,(x0+ww)/n,(y0+hh)/n]
        out['rowsUV']=[[(y0+j)/n,(x0+sp[0])/n,(x0+sp[1]+1)/n] for j,sp in enumerate(reg['spans']) if sp is not None]
        out['tipV']=out['rowsUV'][-1][0]
    # Restore the undisturbed dark underlay only inside the upper relief's
    # measured silhouette. Underlying trim, highlights and the original shell
    # remain continuous right up to the outline.
    underlying=cv2.inpaint(np.minimum(reference,14), (top_coverage>0).astype(np.uint8)*255,4,cv2.INPAINT_NS)
    support=base.copy()
    support[upper_alpha>0]=cv2.resize(underlying,(SIZE,SIZE),interpolation=cv2.INTER_CUBIC)[upper_alpha>0]
    Image.fromarray(support).save(ASSETS/'globe-suite-sockets.png',compress_level=7)
    alpha=art[:,:,3];shape=(alpha>127).astype(np.uint8);inside=cv2.distanceTransform(shape,cv2.DIST_L2,5)
    light=art[:,:,:3].max(2).astype(np.float32)/255
    emboss=np.clip((.08+.50*smooth(inside/22)+.42*light)*255,0,255).astype(np.uint8);emboss[shape==0]=0
    geom=np.stack([np.minimum(code,5)*40,emboss,alpha],axis=2)
    Image.fromarray(geom).save(ASSETS/'globe-suite-glyphs.png',compress_level=8)
    art[alpha==0]=0
    lockup=Image.fromarray(art);lockup.save(ASSETS/'tac9-suite-lockup.png',compress_level=8)
    replacement=art.copy();replacement[:round(SIZE*605/n)]=0
    full=Image.fromarray(base).convert('RGBA');full.alpha_composite(Image.fromarray(replacement));full=full.convert('RGB')
    full.save(ASSETS/'globe-suite-artwork.png',compress_level=8)
    proof=HERE.parent/'verification'/'wordmark-comparison';proof.mkdir(parents=True,exist_ok=True)
    native_full=Image.fromarray(blank).convert('RGBA')
    native_full.alpha_composite(Image.fromarray(replacement).resize((n,n),enlarged))
    native_full=native_full.convert('RGB');native_full.save(proof/'source-preserved-native.png')
    native_ink=np.asarray(Image.fromarray(replacement[:,:,3]).resize((n,n),enlarged))>0
    changed=np.any(np.asarray(native_full)!=reference,axis=2);permitted=(native_mask>0)|native_ink
    supported=cv2.resize(cv2.dilate((native_mask>0).astype(np.uint8),np.ones((11,11),np.uint8)),(SIZE,SIZE),interpolation=cv2.INTER_NEAREST).astype(bool)|(replacement[:,:,3]>0)
    actual=np.any(np.asarray(full)!=original4096,axis=2)
    report={'registeredPlateSha256':hashlib.sha256(clean_path.read_bytes()).hexdigest(),'registeredMaskSha256':hashlib.sha256(mask_path.read_bytes()).hexdigest(),'source':native.filename if hasattr(native,'filename') else 'globe-emblem-honey-centered.png','sourceSha256':hashlib.sha256((ASSETS/'globe-emblem-honey-centered.png').read_bytes()).hexdigest(),'nativeSize':n,'nativeChangedPixels':int(changed.sum()),'nativePixelsChangedOutsideReplacement':int((changed&~permitted).sum()),'upperPixelsChanged':int(changed[:607].sum()),'atlasUpperPixelsChanged':int(actual[:round(SIZE*605/n)].sum()),'atlasPixelsChangedOutsideReplacement':int((actual&~supported).sum()),'sourceUnchangedPercent':100*(1-changed.mean())}
    assert report['nativePixelsChangedOutsideReplacement']==0 and report['upperPixelsChanged']==0 and report['atlasUpperPixelsChanged']==0 and report['atlasPixelsChangedOutsideReplacement']==0,report
    (proof/'source-registration.json').write_text(json.dumps(report,indent=2))
    replacement_mask=Image.fromarray(permitted.astype(np.uint8)*255)
    replacement_mask.save(proof/'native-replacement-mask.png')
    replacement_mask.save(ASSETS/'globe-suite-replacement-mask.png')
    # Source for the Blender cap beneath the independently animated tip models.
    # Only the registered droplets are removed, keeping their original wet lip.
    static=np.array(full)
    for i,o in enumerate(outlets):
        rows=np.array(o['rowsUV']);rx,ry=o['rootUV'];tip=o['tipV']
        ix0=max(0,int(min(rows[:,1])*SIZE)-8);ix1=min(SIZE,int(max(rows[:,2])*SIZE)+8)
        iy0=int(ry*SIZE);iy1=min(SIZE,int(tip*SIZE)+8)
        vy,ux=np.mgrid[iy0:iy1,ix0:ix1]/SIZE
        l=np.interp(vy,rows[:,0],rows[:,1]);r=np.interp(vy,rows[:,0],rows[:,2])
        a=(1-smooth((np.abs(ux-(r+l)*.5)-(r-l)*.5-.00065)/.001))*smooth((tip+.0018-vy)/.001)
        restored=support[iy0:iy1,ix0:ix1].copy()
        if i>=10:
            under=np.asarray(Image.open(ASSETS/'globe-suite-drip-underlay.png').convert('RGBA'));xx0,yy0,ww,hh=rect1
            l=np.clip(np.arange(ix0,ix1)-xx0,0,ww-1);t=np.clip(np.arange(iy0,iy1)-yy0,0,hh-1)
            dry=under[t[:,None],l[None,:]];da=dry[:,:,3:]/255
            valid=(np.arange(iy0,iy1)[:,None]>=yy0)&(np.arange(iy0,iy1)[:,None]<yy0+hh)&(np.arange(ix0,ix1)[None,:]>=xx0)&(np.arange(ix0,ix1)[None,:]<xx0+ww)
            da*=valid[:,:,None]
            restored=np.rint(restored*(1-da)+dry[:,:,:3]*da).astype('uint8')
        dest=static[iy0:iy1,ix0:ix1]
        dest[:]=np.rint(dest*(1-a[:,:,None])+restored*a[:,:,None])
    Image.fromarray(static).save(HERE/'registered-moving-tip-support.png',compress_level=7)
    bounds={}
    for ix,char in enumerate('TaC9',1):
        yy,xx=np.nonzero(code==ix);bounds[char]=[xx.min()/SIZE,yy.min()/SIZE,xx.max()/SIZE,yy.max()/SIZE]
    (ASSETS/'globe-suite-relief.json').write_text(json.dumps({'text':['TaC-_-9','SUITE'],'size':SIZE,'boundsUVTopLeft':bounds,'beads':beads,'dripOutlets':outlets,'dripUnderlayRect':rect1,'topSource':'globe-emblem-honey-centered.png','bottomSource':'Authentic TaC-_-9 T with its exact photograph. S/U/I/E use that same T shoulder, brushed stem and lower cobalt reflection.','bottomSourceSha256':report['sourceSha256'],'aspectPreserved':True},indent=2))
    sheet=Image.new('RGB',(850,455),(12,15,20));draw=ImageDraw.Draw(sheet)
    labelFont=HERE.parent.parent/'tac9-blender-ui-test'/'assets'/'fonts'/'BarlowCondensed-BlackItalic.ttf'
    font=ImageFont.truetype(str(labelFont),22) if labelFont.exists() else ImageFont.load_default(size=22)
    for i,(im,name) in enumerate([(native,'Original globe'),(full,'Original globe with SUITE')]):
        x=10+425*i;draw.text((x,7),name,font=font,fill='#e8ebef');sheet.paste(im.resize((405,405),enlarged),(x,42))
    sheet.save(proof/'source-preserved-comparison.png')
    print(report)
    from center_wordmark import center
    center(HERE,blank,top_coverage,full,support,original4096,report)


if __name__=='__main__':build()
