import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

export const giftCues=[3.82,4.67,5.52];
export const giftIds=['claret','evergreen','tartan'];
export const couponCue={emergesAt:5.84,centeredAt:7.15,widthFraction:.31};
const smooth=(a,b,x)=>{const t=THREE.MathUtils.clamp((x-a)/(b-a),0,1);return t*t*(3-2*t);};
const stock=[
  {paper:'#570b23',ink:'#902742',foil:'#c3a068',ribbon:'#b17d35',rim:'#ddb879',inside:'#b3926f'},
  {paper:'#13372d',ink:'#264d3e',foil:'#96a26b',ribbon:'#861733',rim:'#bd806c',inside:'#ae937d'},
  {paper:'#d8c3a1',ink:'#5a3834',foil:'#96743e',ribbon:'#1c4b38',rim:'#a99a68',inside:'#c6af8e'}
];
const giftNames=['Claret','Fir','Tartan'];
function part(material,style,role){material.name='Gift_'+giftNames[style]+'_'+role;return material;}
function mapFrom(canvas,color=true){
  const texture=new THREE.CanvasTexture(canvas);
  if(color)texture.colorSpace=THREE.SRGBColorSpace;
  texture.anisotropy=8;return texture;
}
function fiberSurface(context,strength,rag=1){
  const {width:w,height:h}=context.canvas,im=context.getImageData(0,0,w,h),d=im.data;
  let seed=62652721;
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    seed=(Math.imul(seed,1664525)+1013904223)>>>0;
    const grain=(seed/4294967296-.5)*.135+.021*Math.sin(1.53*y+.14*Math.sin(x*.13));
    const fiber=.034*Math.sin(x*.091+1.2*Math.sin(y*.019))+.021*Math.cos(y*.042+.42*Math.sin(x*.013));
    const factor=1+strength*(grain+rag*fiber),j=(w*y+x)*4;
    for(let k=0;k<3;k++)d[j+k]*=factor;
  }
  context.putImageData(im,0,0);
}
function canvas2d(n){
  const c=document.createElement('canvas');c.width=c.height=n;return c.getContext('2d');
}
let paperGrain;
function weaveMap(){
  if(paperGrain)return paperGrain;
  const ctx=canvas2d(256),image=ctx.createImageData(256,256);
  let seed=39781;
  for(let y=0;y<256;y++)for(let x=0;x<256;x++){
    seed=(Math.imul(seed,1664525)+1013904223)>>>0;
    const k=(y*256+x)*4;
    const v=127+23*(seed/4294967296-.5)+8*Math.sin(y*1.6+x*.13)+5*Math.cos(x*.64+y*.1);
    image.data[k]=image.data[k+1]=image.data[k+2]=v;image.data[k+3]=255;
  }
  ctx.putImageData(image,0,0);paperGrain=mapFrom(ctx.canvas,false);return paperGrain;
}
function drawFoil(ctx,style){
  // Bespoke, oversized engraving: a fan of scale-leaves for claret, sweeping
  // paired fir branches for the green paper. The same plate feeds all PBR maps.
  ctx.lineCap='round';ctx.lineJoin='round';ctx.lineWidth=3.4;
  function line(points){
    ctx.beginPath();ctx.moveTo(points[0],points[1]);
    if(points.length===4)ctx.lineTo(points[2],points[3]);
    else ctx.bezierCurveTo(...points.slice(2));ctx.stroke();
  }
  for(let a=-1;a<4;a++)for(let b=-1;b<4;b++){
    ctx.save();ctx.translate(210*a+(b%2)*105,218*b);
    if(style===0){
      for(const d of [-1,1]){
        ctx.save();ctx.scale(d,1);
        line([0,86,49,54,76,1,71,-57]);
        line([0,73,28,38,47,14,42,-36]);line([0,68,12,16,16,-13,8,-39]);
        line([0,86,48,71,92,33,103,0]);
        ctx.lineWidth=1.3;line([0,81,45,53,67,5,67,-46]);ctx.lineWidth=3.4;
        ctx.restore();
      }
      ctx.beginPath();ctx.moveTo(0,67);ctx.bezierCurveTo(-15,32,-9,-13,0,-37);ctx.bezierCurveTo(9,-14,15,34,0,67);ctx.stroke();
      ctx.beginPath();ctx.arc(0,88,4.5,0,Math.PI*2);ctx.fill();
    }else{
      ctx.rotate(-.47);
      for(const direction of [-1,1]){
        ctx.save();ctx.scale(direction,1);
        line([0,86,14,30,51,-19,57,-72]);
        for(let k=0;k<6;k++){
          const y=52-k*18,x=9+k*7;
          line([x,y,x+13,y-14,x+21,y-10,x+33,y-27]);
          line([x,y-2,x+6,y-18,x+6,y-24,x+9,y-32]);
        }
        ctx.restore();
      }
      ctx.fillStyle=ctx.strokeStyle;
      for(const [x,y] of [[-5,68],[9,64],[10,78]]){
        ctx.beginPath();ctx.arc(x,y,5.3,0,Math.PI*2);ctx.fill();
      }
    }
    ctx.restore();
  }
}
function printPaper(style){
  const N=640,s=stock[style],ink=canvas2d(N),plate=canvas2d(N),properties=canvas2d(N);
  ink.fillStyle=s.paper;ink.fillRect(0,0,N,N);
  if(style<2){
    plate.strokeStyle=plate.fillStyle='#fff';drawFoil(plate,style);
    ink.save();ink.shadowColor=s.ink;ink.shadowBlur=1;ink.shadowOffsetY=1.4;
    ink.strokeStyle=ink.fillStyle=s.foil;drawFoil(ink,style);ink.restore();
  }else{
    // Broad tartan sets with an alternating warp/weft and hairline brass overcheck.
    for(const transpose of [false,true]){
      ink.save();plate.save();if(transpose){ink.transform(0,1,1,0,0,0);plate.transform(0,1,1,0,0,0);}
      for(let x=-210;x<680;x+=218){
        for(const [left,width,color,alpha] of [[0,74,'#822a34',.78],[12,11,'#54202d',.94],[43,5,'#e0b188',.7],[83,9,'#6b482e',.7],[108,43,'#315042',.75],[118,12,'#213b2e',.64],[155,5,'#6b482e',.76]]){
          ink.globalAlpha=alpha;ink.fillStyle=color;ink.fillRect(x+left,0,width,N);
        }
        plate.fillStyle='#fff';plate.fillRect(x+77,0,2.8,N);
        ink.globalAlpha=.95;ink.fillStyle=s.foil;ink.fillRect(x+77,0,2.8,N);
      }
      ink.restore();plate.restore();
    }
    ink.strokeStyle='rgba(248,226,184,.14)';ink.lineWidth=1.4;
    for(let x=-N;x<N;x+=5){ink.beginPath();ink.moveTo(x,0);ink.lineTo(x+N,N);ink.stroke();}
  }
  // A second registered map distinguishes matte rag paper from pressed foil.
  properties.fillStyle='rgb(136,177,7)';properties.fillRect(0,0,N,N);
  const metal=canvas2d(N);metal.drawImage(plate.canvas,0,0);metal.globalCompositeOperation='source-in';
  metal.fillStyle='rgb(228,71,189)';metal.fillRect(0,0,N,N);properties.drawImage(metal.canvas,0,0);
  const matMap=mapFrom(properties.canvas,false);
  fiberSurface(ink,1.28);
  return part(new THREE.MeshPhysicalMaterial({
    map:mapFrom(ink.canvas),metalnessMap:matMap,roughnessMap:matMap,
    roughness:1,metalness:.83,bumpMap:matMap,bumpScale:.00053,
    clearcoat:.11,clearcoatRoughness:.46,envMapIntensity:.58
  }),style,'PaperPrint');
}
function satin(style){
  const s=stock[style], g=weaveMap();
  const dye=canvas2d(384);dye.fillStyle=s.ribbon;dye.fillRect(0,0,384,384);
  const shading=dye.createLinearGradient(0,0,0,384);
  for(const [t,c] of [[0,'rgba(43,15,4,.3)'],[.10,'rgba(61,22,9,.17)'],[.34,'rgba(253,215,158,.12)'],[.51,'rgba(120,82,49,.03)'],[.73,'rgba(56,17,10,.13)'],[.91,'rgba(230,198,142,.10)'],[1,'rgba(34,12,4,.28)']])shading.addColorStop(t,c);
  dye.fillStyle=shading;dye.fillRect(0,0,384,384);
  dye.strokeStyle='rgba(247,224,175,.15)';dye.lineWidth=.8;
  for(let x=-384;x<500;x+=4.4){dye.beginPath();dye.moveTo(x,0);dye.lineTo(x+293,384);dye.stroke();}
  fiberSurface(dye,.69);
  const surface=new THREE.MeshPhysicalMaterial({map:mapFrom(dye.canvas),roughness:style===1?.46:.34,metalness:style===0?.29:.11,
    sheen:.70,sheenRoughness:.39,sheenColor:new THREE.Color(s.ribbon).lerp(new THREE.Color('#f2cbb1'),.16),
    anisotropy:.68,anisotropyRotation:Math.PI*.5,bumpMap:g,bumpScale:.00032,side:THREE.DoubleSide,envMapIntensity:.67});
  const selvage=new THREE.MeshStandardMaterial({color:s.rim,roughness:.38,metalness:.6,side:THREE.DoubleSide});
  return [part(surface,style,'Satin'),part(selvage,style,'Selvage')];
}
function fabricPath(control,width,materials,{axis=[0,0,1],twist=.70,notch=false,camber=.09}={}){
  const curve=new THREE.CatmullRomCurve3(control.map(v=>new THREE.Vector3(...v)),false,'centripetal');
  const pos=[],uv=[],indices=[],bands=[-1,-.945,-.895,-.56,0,.56,.895,.945,1],rows=38;
  const main=[],edge=[];
  for(let i=0;i<=rows;i++){
    const u=i/rows,point=curve.getPointAt(u),tangent=curve.getTangentAt(u);
    const across=new THREE.Vector3(...axis);across.addScaledVector(tangent,-across.dot(tangent));
    if(across.lengthSq()<.00015)across.set(1,0,0).addScaledVector(tangent,-tangent.x);
    across.normalize().applyAxisAngle(tangent,twist*Math.sin(u*Math.PI*1.9+.21));
    const normal=new THREE.Vector3().crossVectors(tangent,across).normalize();
    for(let j=0;j<bands.length;j++){
      const v=bands[j],widthHere=width*(.88+.12*Math.sin(u*Math.PI)),gather=.026*Math.cos(v*Math.PI*2)*(Math.abs(2*u-1)**7);
      const p=point.clone().addScaledVector(across,v*widthHere/2)
        .addScaledVector(normal,width*((1-v*v)*camber+gather));
      if(notch&&u>.86)p.addScaledVector(tangent,-width*.47*(1-Math.abs(v))*smooth(.86,1,u));
      pos.push(p.x,p.y,p.z);uv.push(u,(1+v)/2);
      if(i<rows&&j+1<bands.length){
        const k=i*bands.length+j,off=bands.length;
        const group=(j===0||j===bands.length-2)?edge:main;
        group.push(k,k+off,k+1,k+1,k+off,k+off+1);
      }
    }
  }
  indices.push(...main,...edge);
  const g=new THREE.BufferGeometry();g.setAttribute('position',new THREE.Float32BufferAttribute(pos,3));
  g.setAttribute('uv',new THREE.Float32BufferAttribute(uv,2));g.setIndex(indices);
  g.addGroup(0,main.length,0);g.addGroup(main.length,edge.length,1);g.computeVertexNormals();
  return new THREE.Mesh(g,materials);
}
function box(parent,w,h,d,x,y,z,mat,round=.007){
  const mesh=new THREE.Mesh(new RoundedBoxGeometry(w,h,d,2,Math.min(round,w*.25,h*.25,d*.25)),mat);
  mesh.position.set(x,y,z);parent.add(mesh);return mesh;
}
function shadowTexture(){
  const c=canvas2d(256),n=c.canvas.width,im=c.createImageData(n,n);
  for(let y=0;y<n;y++)for(let x=0;x<n;x++){
    const u=Math.abs(2*x/(n-1)-1),v=Math.abs(2*y/(n-1)-1);
    const edge=Math.hypot(Math.max(0,(u-.56)/.44),Math.max(0,(v-.56)/.44));
    const near=Math.exp(-23*edge*edge),far=Math.exp(-4.8*edge*edge);
    const k=(n*y+x)*4;im.data[k]=9;im.data[k+1]=5;im.data[k+2]=3;im.data[k+3]=Math.round(255*(.62*near+.27*far));
  }
  c.putImageData(im,0,0);return mapFrom(c.canvas);
}
function liningPaper(style){
  const ctx=canvas2d(512);ctx.fillStyle=stock[style].inside;ctx.fillRect(0,0,512,512);
  const shade=ctx.createRadialGradient(263,243,45,257,248,340);
  shade.addColorStop(0,'rgba(244,214,176,.10)');shade.addColorStop(.77,'rgba(72,40,20,.13)');shade.addColorStop(1,'rgba(49,27,13,.38)');
  ctx.fillStyle=shade;ctx.fillRect(0,0,512,512);
  for(const [offset,color] of [[13,'rgba(103,76,45,.53)'],[16,'rgba(251,223,177,.40)']]){
    ctx.strokeStyle=color;ctx.lineWidth=1.8;ctx.strokeRect(offset,offset,512-2*offset,512-2*offset);
  }
  fiberSurface(ctx,1.9);
  return part(new THREE.MeshStandardMaterial({map:mapFrom(ctx.canvas),roughness:.93,bumpMap:weaveMap(),bumpScale:.0008}),style,'Liner');
}
function creasedFace(w,h,mat,style,isLid){
  const g=new THREE.PlaneGeometry(w-.0025,h-.002,34,24),p=g.getAttribute('position'),uv=g.getAttribute('uv'),colors=[];
  for(let i=0;i<p.count;i++){
    const u=uv.getX(i),v=uv.getY(i),a=2*u-1;
    const seam=Math.exp(-Math.pow((Math.abs(a)-(.43+v*.84))/.067,2))*Math.max(0,1-v/.65);
    const boundary=Math.sin(u*Math.PI)*Math.sin(v*Math.PI);
    const bobble=.0017*Math.sin(7.9*a+4*v+style)+.0013*Math.sin(13*a-7*v+style*.69);
    p.setZ(i,.008+(isLid?.22:1)*boundary*(bobble+.0071*seam));
    const corner=Math.max(0,Math.abs(a)-.78)/.22;
    const shadow=.14*(1-v)**3+.13*corner**2+.11*Math.exp(-(1-v)*17)+.07*seam+.095*Math.exp(-v*24);
    const clothOcclusion=.067*Math.exp(-Math.pow((Math.abs(a)-.16)/.042,2));
    const luminance=1-shadow-clothOcclusion;colors.push(luminance,luminance,luminance);
  }
  g.setAttribute('color',new THREE.Float32BufferAttribute(colors,3));g.computeVertexNormals();
  return new THREE.Mesh(g,mat);
}
function paperFold(parent,points,material,width,height,atZ){
  const flat=[],uv=[];
  for(const [x,y,z] of points){flat.push(x,y,atZ+z);uv.push(x/width+.5,y/height+.5);}
  const geom=new THREE.BufferGeometry();geom.setAttribute('position',new THREE.Float32BufferAttribute(flat,3));
  geom.setAttribute('uv',new THREE.Float32BufferAttribute(uv,2));geom.setIndex([0,1,2]);geom.computeVertexNormals();
  const mesh=new THREE.Mesh(geom,material);parent.add(mesh);
}
function tissueSheet(i,style){
  const nu=32,nv=12,vertices=[],uv=[],cols=[],ind=[],phase=i*2.399+style;
  const palette=[['#d8b98f','#b88364'],['#d2b59f','#b68c78'],['#dfd2b3','#94a18a']][style];
  const tint=new THREE.Color(palette[i%2]);const dark=new THREE.Color('#674a37');
  const material=new THREE.MeshPhysicalMaterial({color:0xffffff,vertexColors:true,roughness:.86,metalness:0,
    sheen:.24,sheenColor:0xc9af8a,sheenRoughness:.85,side:THREE.DoubleSide,transparent:true,
    opacity:i%2?.79:.69,depthWrite:false,envMapIntensity:.34});
  part(material,style,'Tissue'+i);
  for(let row=0;row<=nv;row++)for(let col=0;col<=nu;col++){
    const u=col/nu,v=row/nv,s=u*2-1;
    const ridge=Math.sin((u*4.4+.07*Math.sin(v*4+phase))*Math.PI*2+phase);
    const fine=Math.sin(u*39+phase*.4+v*3)*.13;
    const crimp=Math.sign(ridge)*Math.pow(Math.abs(ridge),.64);
    const torn=Math.sin(9*u+phase)*.27+Math.cos(u*17-phase)*.16+Math.cos(u*33+phase)*.05;
    const crest=.105+.037*torn+.035*Math.cos(u*Math.PI*2+phase)+.038*Math.abs(s)**2;
    vertices.push(s*(.031+.116*v)+.012*Math.sin(v*3+phase)*v,
      v*crest-.014*s*s*v+v*(.014*crimp+.008*fine),
      .102*v*v+.023*s*v+(.004+.020*v)*crimp+.007*v*fine);
    uv.push(u,v);
    const dye=tint.clone().lerp(dark,.49*(1-v)**1.4+.23*(1-crimp)/2);cols.push(dye.r,dye.g,dye.b);
    if(col<nu&&row<nv){const j=row*(nu+1)+col;ind.push(j,j+1,j+nu+1,j+1,j+nu+2,j+nu+1);}
  }
  const g=new THREE.BufferGeometry();g.setAttribute('position',new THREE.Float32BufferAttribute(vertices,3));g.setAttribute('color',new THREE.Float32BufferAttribute(cols,3));
  g.setAttribute('uv',new THREE.Float32BufferAttribute(uv,2));g.setIndex(ind);g.computeVertexNormals();
  const leaf=new THREE.Mesh(g,material);leaf.castShadow=false;return leaf;
}
function wrapping(scene,style,dimensions,shadow){
  const [w,h,d]=dimensions,root=new THREE.Group();scene.add(root);
  const s=stock[style],paper=printPaper(style),ribbons=satin(style),rw=w*.144,thin=.012;
  const lining=liningPaper(style),facePaper=part(paper.clone(),style,'PaperFace');facePaper.vertexColors=true;
  const turnIn=part(new THREE.MeshStandardMaterial({color:s.ink,roughness:.61}),style,'TurnIn');
  const folded=part(paper.clone(),style,'PaperSeam');folded.color.setRGB(.925,.925,.925);folded.side=THREE.DoubleSide;
  const innerBed=part(new THREE.MeshStandardMaterial({color:style===2?'#6f5340':'#5b4335',roughness:.94}),style,'Bed');
  box(root,w,.016,d,0,.01,0,lining);box(root,w-.017,.012,d-.017,0,.041,0,innerBed);
  function wall(parent,width,height,angle,x,y,z,isLid=false){
    const face=new THREE.Group();face.rotation.y=angle;face.position.set(x,y,z);parent.add(face);
    const body=box(face,width,height,thin,0,0,0,paper,.0035);
    const skin=creasedFace(width,height,facePaper,style,isLid);face.add(skin);
    if(!isLid&&angle===0)skin.name='frontGiftWall-'+giftIds[style];
    box(face,width-.005,height-.006,.003,0,0,-.007,lining,.001);
    // Paper wraps back over the lip. A darker paper turnover reads along the open rim.
    box(face,width+.002,.006,.016,0,height/2-.001,.0005,turnIn,.0018);
    if(!isLid){
      for(const side of [-1,1]){
        const cx=side*(width/2-.004),cy=-height/2+.004,end=cx-side*width*.30;
        const points=side>0?[[cx,cy,0],[cx,cy+height*.43,.0019],[end,cy,.0031]]:
          [[cx,cy,0],[end,cy,.0031],[cx,cy+height*.43,.0019]];
        paperFold(face,points,folded,width,height,.009);
      }
    }
    // The cloth bulges slightly across its width and rolls over the lower corner.
    const hy=height/2;
    const belt=fabricPath([[0,-hy-.001,.006],[0,-hy+.005,.014],
      [0,-hy*.45,.014],[0,hy-.004,.014],[0,hy+.001,.005]],rw,ribbons,
      {axis:[1,0,0],twist:0,camber:-.080});
    if(!isLid&&angle===0)belt.name='frontGiftRibbon-'+giftIds[style];
    face.add(belt);
    return body;
  }
  wall(root,w,h,0,0,h/2,d/2);wall(root,w,h,Math.PI,0,h/2,-d/2);
  wall(root,d,h,Math.PI/2,w/2,h/2,0);wall(root,d,h,-Math.PI/2,-w/2,h/2,0);
  const lid=new THREE.Group();root.add(lid);
  const lw=w+.043,ld=d+.043,lh=.064,top=.035;
  box(lid,lw,.013,ld,0,top-.004,0,paper,.0045);
  // The cover is hollow so an open lid shows four real return flanges, folded liner and a recessed top.
  box(lid,lw-.018,.003,ld-.018,0,top-.012,0,lining,.001);
  wall(lid,lw,lh,0,0,0,ld/2);wall(lid,lw,lh,Math.PI,0,0,-ld/2);
  wall(lid,ld,lh,Math.PI/2,lw/2,0,0);wall(lid,ld,lh,-Math.PI/2,-lw/2,0,0);
  lid.add(fabricPath([[0,top+.002,-ld/2-.002],[0,top+.006,-ld*.25],
    [0,top+.006,ld*.25],[0,top+.002,ld/2+.002]],rw,ribbons,{axis:[1,0,0],twist:0,camber:.025}));
  lid.add(fabricPath([[-lw/2-.002,top+.003,0],[-lw*.23,top+.009,.002],
    [lw*.23,top+.009,-.002],[lw/2+.002,top+.003,0]],rw,ribbons,{axis:[0,0,1],twist:0,camber:.025}));
  const bow=new THREE.Group();bow.rotation.y=[-.18,.21,-.1][style];lid.add(bow);
  // Wide pleated wired satin follows two full asymmetric loops and a back loop.
  for(const sign of [-1,1]){
    const a=w*(sign>0?.30:.269),rise=w*(sign>0?.141:.172);
    bow.add(fabricPath([[0,top+.023,0],[a*.44*sign,top+rise*.62,-.017],
      [a*.9*sign,top+rise,-.029*sign],[a*sign,top+rise*.73,.012],
      [a*.88*sign,top+rise*.34,.057],[a*.43*sign,top+.014,.046],[0,top+.023,.004]],rw*.77,ribbons,
      {axis:[0,0,1],twist:sign*.69,camber:.095}));
    bow.add(fabricPath([[0,top+.022,0],[sign*a*.48,top+.021,.052],
      [sign*a*.75,top+.013,ld*.33],[sign*a*.87,top+.015,ld*.49],
      [sign*a*.84,top-.020,ld*.52],[sign*a*.78,top-.058,ld*.526]],
      rw*.65,ribbons,{axis:[1,0,0],twist:sign*.68,notch:true,camber:.065}));
  }
  bow.add(fabricPath([[0,top+.018,0],[-.042,top+.06,-.05],[-.056,top+w*.13,-.085],
    [-.01,top+w*.15,-.087],[.031,top+.065,-.061],[0,top+.019,0]],rw*.61,ribbons,
    {axis:[1,0,.16],twist:-.58}));
  const knot=new THREE.Mesh(new THREE.SphereGeometry(1,20,12),ribbons[0]);
  knot.scale.set(rw*.32,rw*.276,rw*.36);knot.position.set(0,top+.04,.002);knot.rotation.z=.14;bow.add(knot);
  const knotBand=fabricPath([[0,top+.018,.025],[.003,top+.041,.036],[-.003,top+.062,.018],
    [-.006,top+.066,-.009],[-.008,top+.039,-.028]],rw*.39,ribbons,{axis:[1,0,0],twist:.16,camber:.13});
  bow.add(knotBand);
  const tissue=new THREE.Group();root.add(tissue);
  for(let i=0;i<7;i++){
    const a=(i+.28)*Math.PI*2/7,leaf=tissueSheet(i,style);
    leaf.rotation.set(-.04+.105*Math.sin(i*5+style),a,.10*Math.sin(i*.8+style));
    leaf.scale.set(.86+.16*Math.sin(i*7+style),.78+.27*Math.cos(i*3.3+style),1);
    leaf.position.set(Math.sin(a)*w*.225,.009*(i%3),Math.cos(a)*d*.22);tissue.add(leaf);
  }
  const pool=new THREE.Mesh(new THREE.PlaneGeometry(w*1.66,d*1.72),new THREE.MeshBasicMaterial({map:shadow,transparent:true,depthWrite:false}));
  pool.rotation.x=-Math.PI/2;pool.position.y=.002;root.add(pool);pool.renderOrder=-1;
  // The velvet stops bouncing light at the gift's footprint. The second,
  // broader footprint falls away toward the side opposite the warm tree key.
  const falloff=new THREE.Mesh(new THREE.PlaneGeometry(w*1.94,d*2.37),
    new THREE.MeshBasicMaterial({map:shadow,transparent:true,opacity:.51,depthWrite:false}));
  falloff.position.set(w*.054,.001,-d*.035);falloff.rotation.x=-Math.PI/2;falloff.renderOrder=-2;root.add(falloff);
  root.traverse(child=>{if(child.isMesh&&child!==pool&&!child.material?.transparent){child.castShadow=true;child.receiveShadow=true;}});
  const shade=new THREE.Mesh(new THREE.PlaneGeometry(w*2.05,d*2.65),new THREE.ShadowMaterial({opacity:.49,depthWrite:false}));
  shade.rotation.x=-Math.PI/2;shade.receiveShadow=true;shade.position.y=.004;root.add(shade);shade.renderOrder=-1;
  return {root,lid,tissue,w,h,d};
}
export function pointOnDepth(u,v,z,camera){
  const point=new THREE.Vector3(u*2-1,1-v*2,0).unproject(camera),delta=point.sub(camera.position);
  return camera.position.clone().addScaledVector(delta,(z-camera.position.z)/delta.z);
}
export async function placeGifts(scene,showStudioCoupon){
  // A low warm room key casts bow, lid, and contact shadows onto the photographed velvet skirt.
  const lamp=new THREE.DirectionalLight(0xffdcad,2.25);lamp.position.set(-2.4,2.3,2.6);lamp.target.position.set(0,-1.22,.45);
  lamp.castShadow=true;lamp.shadow.mapSize.set(2048,2048);lamp.shadow.bias=-.00012;lamp.shadow.normalBias=.002;
  Object.assign(lamp.shadow.camera,{left:-2.35,right:2.35,top:1.45,bottom:-1.45,near:.1,far:10});lamp.shadow.camera.updateProjectionMatrix();scene.add(lamp,lamp.target);
  const shadow=shadowTexture();
  const items=[
    wrapping(scene,0,[.69,.34,.46],shadow),
    wrapping(scene,1,[.59,.43,.45],shadow),
    wrapping(scene,2,[.68,.29,.48],shadow)
  ];
  const places=[[.335,.887,.39,-.24],[.66,.879,.39,.27],[.5,.945,.64,-.09]];
  let coupon;
  if(showStudioCoupon){
    const couponMap=await new THREE.TextureLoader().loadAsync('/christmas-coupon.webp');
    couponMap.colorSpace=THREE.SRGBColorSpace;couponMap.anisotropy=8;
    coupon=new THREE.Mesh(new THREE.PlaneGeometry(1,.5),new THREE.MeshBasicMaterial({map:couponMap,alphaTest:.45,toneMapped:false,side:THREE.DoubleSide}));
    coupon.name='claimCoupon';scene.add(coupon);
  }
  function pose(time,idle,camera,room,selection){
    const openness=[];
    for(let i=0;i<items.length;i++){
      const {root,lid,tissue,h}=items[i], [u,v,z,turn]=places[i];
      const screen=room.screenPoint(u,v);root.position.copy(pointOnDepth(screen[0],screen[1],z,camera));root.rotation.y=turn;
      const cue=selection ? .45 : giftCues[i];
      const progress=idle||(selection&&selection!==giftIds[i])?0:smooth(cue,cue+.79,time);
      const arc=Math.sin(Math.PI*progress),sign=i===1?-1:1;
      openness.push(progress);
      lid.position.set(sign*(.13*arc+.21*progress),h+.034+.24*arc+.11*progress,-.25*progress);
      lid.rotation.set(-1.29*progress,sign*.20*progress,-sign*.19*arc);
      tissue.visible=progress>.08;tissue.position.y=h-.094+.071*progress;
      tissue.scale.y=.42+.63*progress+.035*Math.sin(time*6+i)*progress;
      root.updateMatrixWorld(true);
    }
    const t=idle||!coupon?0:smooth(selection?1.23:couponCue.emergesAt,selection?3.50:couponCue.centeredAt,time);
    const gift=items[selection?giftIds.indexOf(selection):2];
    if(coupon)coupon.visible=t>0;
    if(t>0){
      const lift=smooth(0,.32,t),travel=smooth(.24,1,t);
      const start=gift.root.localToWorld(new THREE.Vector3(0,gift.h*.63+lift*.29,0));
      const end=pointOnDepth(.5,.5,1.85,camera),right=pointOnDepth(.5+couponCue.widthFraction,.5,1.85,camera);
      coupon.position.copy(start).lerp(end,travel);coupon.position.x+=.076*Math.sin(Math.PI*travel);
      coupon.scale.setScalar(THREE.MathUtils.lerp(.26+.13*lift,end.distanceTo(right),travel));
      coupon.quaternion.copy(camera.quaternion);
      coupon.rotateY(-.57*(1-travel));coupon.rotateX(-.35*(1-travel));coupon.rotateZ(.12*Math.sin(t*Math.PI*1.25)*(1-travel));
    }
    return {openness,couponProgress:t};
  };
  pose.items=items;
  return pose;
}
