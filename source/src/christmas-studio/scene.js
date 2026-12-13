// Offline 4K ornament studio. Customers play the finished film through the Suite's native-ready player.
import * as THREE from 'three';
import { TessellateModifier } from 'three/addons/modifiers/TessellateModifier.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { wordmarkForms, registeredForms } from './wordmark.js';
import { placeChristmasRoom } from './room-light.js';
import { placeGifts,pointOnDepth } from './gifts.js';
import { giftEntryTime } from './picker-motion.js';

const params=new URLSearchParams(location.search);
const emblem = params.has('emblem');
const candy=params.get('letterStyle')!=='ruby';
const photographed=params.has('photographed');
const giftSelection=params.get('pick');
const choiceScene=Boolean(giftSelection)||params.has('choices');
const canvas = document.querySelector('#scene');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, preserveDrawingBuffer: true, powerPreference:'high-performance' });
renderer.setClearColor(0, 0);
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.04;
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(33,1,.01,64);
const world = new THREE.Group();
scene.add(world);
const tau = Math.PI*2;
const clamp = x => Math.max(0,Math.min(1,x));
const smooth = (a,b,t) => {const n=clamp((t-a)/(b-a));return n*n*(3-2*n);};
let seed=17341;
function random() { seed=(Math.imul(1664525,seed)+1013904223)>>>0;return seed/4294967296; }

// Long angled strip boxes produce crisp reflection ribbons in the glass.
// A burgundy wall and a blue-grey reflector keep polished edges readable on both sides.
function studioLights(){
  const w=512,h=256,rgb=new Float32Array(w*h*4);
  const strips=[
    [-.22,.36,.065,.36,.32,[5.8,4.35,2.9]], [.22,.44,.036,.31,-.30,[3.4,4.15,4.8]],
    [-.065,.68,.37,.032,.20,[4.0,3.7,3.25]], [.38,.63,.14,.045,-.18,[2.0,2.15,2.3]],
    [-.38,.51,.12,.14,.12,[.8,.14,.09]], [.005,.47,.05,.19,.2,[.24,.36,.37]]
  ];
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    const u=x/w-.5,v=y/h;const col=[.10,.115,.125];
    for(const [cx,cy,sx,sy,tilt,tint] of strips){
      let dx=u-cx+tilt*(v-cy);dx-=Math.round(dx);
      const dist=Math.pow(dx/sx,6)+Math.pow((v-cy)/sy,6);
      const val=Math.exp(-Math.min(22,dist));
      for(let n=0;n<3;n++)col[n]+=tint[n]*val;
    }
    const i=4*(y*w+x);rgb.set([...col,1],i);
  }
  const tex=new THREE.DataTexture(rgb,w,h,THREE.RGBAFormat,THREE.FloatType);
  tex.mapping=THREE.EquirectangularReflectionMapping;tex.needsUpdate=true;return tex;
}
const pmrem=new THREE.PMREMGenerator(renderer);
const softboxes=studioLights();scene.environment=pmrem.fromEquirectangular(softboxes).texture;
scene.environmentIntensity=.86;softboxes.dispose();pmrem.dispose();
function light(color,intensity,x,y,z) {
  const key = new THREE.DirectionalLight(color,intensity);
  key.position.set(x,y,z);scene.add(key);
  return key;
}
scene.add(new THREE.HemisphereLight(0xf8efe0,0x253131,.96));
light(0xffe6be,2.2,-4,5,4);
const edge=light(0xffead2,2.4,4,3,-1);
light(0x9acdf1,.92,-2,.5,-3);
const metal=(color,roughness=.27)=>new THREE.MeshStandardMaterial({color,roughness,metalness:.85,envMapIntensity:1.12});
const brass=metal(0xdca350,.27);
const highlight=metal(0xffdf9c,.23);
const darkGold=metal(0x835827,.36);
brass.name='Turned brass';highlight.name='Polished champagne fillets';darkGold.name='Antique gold recess';
function letterEnamel(lower){
  const coat=new THREE.MeshPhysicalMaterial({color:0xffffff,metalness:.22,roughness:.205,clearcoat:1,clearcoatRoughness:.12,envMapIntensity:.84});
  coat.name=lower?'SUITE peppermint enamel':'TaC-_-9 peppermint enamel';
  const primary=new THREE.Color(lower?0x39b57c:0xc8113c),secondary=new THREE.Color(lower?0x7bf0a7:0xff4d59);
  coat.onBeforeCompile=shader=>{
    shader.uniforms.letterDark={value:primary};
    shader.uniforms.letterLight={value:secondary};
    shader.vertexShader='attribute vec2 letterUv;varying vec2 vLetterUv;\n'+shader.vertexShader;
    shader.vertexShader=shader.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\nvLetterUv=letterUv;');
    shader.fragmentShader='varying vec2 vLetterUv;uniform vec3 letterDark,letterLight;\n'+shader.fragmentShader;
    const pattern=candy?`
      float stripe=fract((vLetterUv.x-.68*vLetterUv.y)*4.);
      float red=1.-smoothstep(.46,.475,stripe);
      float hair=1.-smoothstep(.014,.025,abs(stripe-.56));
      diffuseColor.rgb=mix(mix(vec3(.93,.83,.65),vec3(.66,.012,.032),red),vec3(.75,.02,.039),hair);
    `:`
      float facet=.30+.29*cos((vLetterUv.y-.16)*11.+vLetterUv.x*.85);
      float satin=.025*sin(vLetterUv.x*440.+vLetterUv.y*35.);
      diffuseColor.rgb=mix(letterDark,letterLight,clamp(facet+satin,0.,1.));
    `;
    shader.fragmentShader=shader.fragmentShader.replace('#include <color_fragment>','#include <color_fragment>\n'+pattern);
  };
  coat.customProgramCacheKey=()=> 'holiday-enamel-'+(candy?'candy':lower?'jade':'ruby');
  return coat;
}
const garnet=new THREE.MeshPhysicalMaterial({color:0x880b23,metalness:.34,roughness:.15,clearcoat:1});
garnet.name='Faceted garnet';
function mesh(geo,material,parent=world) { const m=new THREE.Mesh(geo,material);parent.add(m);return m; }

// The enamel artwork is continuous across the seam. The narrow turned lines and settings are real geometry.
function enamelMap() {
  const cv=document.createElement('canvas');cv.width=4096;cv.height=2048;
  const ctx=cv.getContext('2d'),w=cv.width,h=cv.height;
  const field=ctx.createLinearGradient(0,0,0,h);
  for(const [t,c] of [[0,'#430219'],[.16,'#980a29'],[.28,'#740625'],[.305,'#033c2a'],[.40,'#08513b'],[.52,'#073d2e'],[.695,'#053824'],[.715,'#7a0a25'],[.86,'#a71330'],[1,'#420919']])field.addColorStop(t,c);
  ctx.fillStyle=field;ctx.fillRect(0,0,w,h);
  for(let k=0;k<38;k++){
    const x=k*w/36;
    for(const bottom of [false,true]){
      ctx.save();ctx.translate(x,bottom?h:0);ctx.scale(1,bottom?-1:1);
      const length=h*(.20+(.017*Math.cos(k*Math.PI))),span=w/39;
      ctx.beginPath();ctx.moveTo(-span*.43,0);
      ctx.bezierCurveTo(-span*.62,length*.25,-span*.18,length*.82,0,length);
      ctx.bezierCurveTo(span*.15,length*.82,span*.6,length*.2,span*.43,0);ctx.closePath();
      ctx.fillStyle=k%2?'#0c5037':'#105641';ctx.fill();
      ctx.strokeStyle='#bf9054';ctx.lineWidth=2.2;ctx.stroke();
      ctx.restore();
    }
  }
  // Incised interlacing wave pattern, confined to the two gold band shoulders.
  for(const y of [.322,.678])for(const sign of [-1,1]){
    ctx.beginPath();
    for(let x=0;x<=w;x+=2){const v=y*h+sign*Math.sin(x/w*tau*48)*9;x?ctx.lineTo(x,v):ctx.moveTo(x,v);}
    ctx.strokeStyle='#c59857';ctx.lineWidth=2.1;ctx.stroke();
  }
  // Gold engine turning and a second fine line of repeating lozenges sit below the shoulder rings.
  for(const y of [.258,.742])for(let lane=0;lane<6;lane++){
    ctx.beginPath();
    for(let x=0;x<=w;x+=2){
      const wave=Math.sin(x/w*tau*44+lane*.38)*5.5;
      const yy=y*h+wave+lane*2;x?ctx.lineTo(x,yy):ctx.moveTo(x,yy);
    }
    ctx.lineWidth=1.2;ctx.strokeStyle=lane%2?'#b26f45':'#71233b';ctx.stroke();
  }
  const tex=new THREE.CanvasTexture(cv);tex.colorSpace=THREE.SRGBColorSpace;tex.anisotropy=8;
  return tex;
}
const enamel=new THREE.MeshPhysicalMaterial({map:enamelMap(),roughness:.3,metalness:.28,clearcoat:.85,clearcoatRoughness:.13,envMapIntensity:.65});
enamel.name='Cranberry and fir kiln-fired lacquer';
mesh(new THREE.SphereGeometry(1,160,96),enamel).name='Spherical enamel body';
const [filigree,plate]=await Promise.all([
  new GLTFLoader().loadAsync('./ornament-filigree.glb'),
  fetch('./registered-wordmark.json').then(r=>r.json())
]);
world.add(filigree.scene);
function latitude(y,wire,material,r=Math.sqrt(1-y*y)) {
  const ring=mesh(new THREE.TorusGeometry(r,wire,10,160),material);
  ring.rotation.x=Math.PI/2;ring.position.y=y;return ring;
}
for (const sign of [-1,1]){
  latitude(sign*.575,.013,brass);
  latitude(sign*.55,.0048,highlight);
  latitude(sign*.62,.0039,darkGold);
  const pin=new THREE.SphereGeometry(1,10,7);
  for(let i=0;i<56;i++){
    const a=tau*(i+.32)/56,r=Math.sqrt(1-.595**2);
    const pearl=mesh(pin,i%4===0?garnet:highlight);
    pearl.position.set(r*Math.sin(a),sign*.595,r*Math.cos(a));
    pearl.scale.setScalar(i%4===0?.014:.0068);
  }
}
latitude(.972,.008,brass);latitude(-.973,.009,brass);
// The crown is pressed brass, with a scalloped apron, two turned rails and a real wire bail.
const crown=mesh(new THREE.CylinderGeometry(.119,.171,.104,54),brass);crown.position.y=1.026;
for(let i=0;i<24;i++){
  const a=tau*i/24;
  const flute=mesh(new THREE.SphereGeometry(1,10,8),i%2?brass:highlight);
  flute.scale.set(.015,.065,.011);flute.rotation.y=a;
  flute.position.set(.151*Math.sin(a),1.01,.151*Math.cos(a));
}
latitude(1.075,.009,highlight,.118);latitude(.997,.006,highlight,.156);
const eyelet=mesh(new THREE.TorusGeometry(.082,.011,14,72),highlight);eyelet.position.y=1.156;
const swivel=mesh(new THREE.TorusGeometry(.043,.009,10,48),brass);swivel.position.y=1.077;swivel.rotation.y=.8;
let tether;
if(!emblem){
  // The tether follows the crown's bail; it stays in world space while the swivel and ornament turn.
  tether=mesh(new THREE.CylinderGeometry(.0036,.0038,1,8),highlight,scene);
}

function textFace(parent,text,y,width){
  const forms=text==='SUITE'?wordmarkForms(THREE,text):registeredForms(THREE,plate);
  const layers=[
    { material:metal(candy?0x0d4b37:0x332319,.3), depth:.028, bevel:.035, advance:.001 },
    { material:highlight, depth:.015, bevel:.025, advance:.017 },
    { material:letterEnamel(text==='SUITE'), depth:.009, bevel:.004, advance:.029 }
  ];
  const bounds=new THREE.ShapeGeometry(forms);bounds.computeBoundingBox();
  const box=bounds.boundingBox;const center=box.getCenter(new THREE.Vector3());
  const ratio=width/(box.max.x-box.min.x);bounds.dispose();
  for(const layer of layers){
    const flat=new THREE.ExtrudeGeometry(forms,{depth:layer.depth,bevelThickness:layer.bevel,bevelSize:layer.bevel,bevelSegments:3,curveSegments:8});
    const geo=new TessellateModifier(.09,5).modify(flat);flat.dispose();
    const vertices=geo.attributes.position,linearUv=new Float32Array(vertices.count*2);
    const normals=geo.attributes.normal,normal=new THREE.Vector3();
    for(let i=0;i<vertices.count;i++){
      const lon=(vertices.getX(i)-center.x)*ratio;
      const yy=(vertices.getY(i)-center.y)*ratio+y;
      linearUv[i*2]=lon;linearUv[i*2+1]=yy;
      const radius=Math.sqrt(1-yy*yy),relief=1.002+vertices.getZ(i)*ratio+layer.advance;
      vertices.setXYZ(i,relief*radius*Math.sin(lon),relief*yy,relief*radius*Math.cos(lon));
      const s=Math.sin(lon),c=Math.cos(lon),nx=normals.getX(i),ny=normals.getY(i),nz=normals.getZ(i);
      normal.set(c*nx-s*yy*ny+s*radius*nz,radius*ny+yy*nz,-s*nx-c*yy*ny+c*radius*nz).normalize();
      normals.setXYZ(i,normal.x,normal.y,normal.z);
    }
    const letteringCoordinates=new THREE.BufferAttribute(linearUv,2);
    geo.setAttribute('letterUv',letteringCoordinates);
    geo.setAttribute('uv1',letteringCoordinates);
    if(!layer.material.name)layer.material.name='Emerald metal return';
    mesh(geo,layer.material,parent).name=text+' • '+layer.material.name;
  }
}
function mountDivider(group){
  const points=[];
  for(let i=0;i<=40;i++){const a=(i/40-.5)*1.44;points.push(new THREE.Vector3(1.012*Math.sin(a),.012,1.012*Math.cos(a)));}
  mesh(new THREE.TubeGeometry(new THREE.CatmullRomCurve3(points),48,.007,8,false),highlight,group);
  const stone=mesh(new THREE.OctahedronGeometry(.035),garnet,group);stone.position.set(0,.012,1.025);stone.scale.set(1.6,.7,.49);
}
for(const a of [0,Math.PI]){
  const plaque=new THREE.Group();world.add(plaque);plaque.rotation.y=a;
  plaque.name=a?'Reverse registration':'Obverse registration';
  textFace(plaque,'TaC-_-9',.26,1.75);textFace(plaque,'SUITE',-.202,1.12);mountDivider(plaque);
}
// Six-fold cut-metal maker's marks in the two open side panels.
function tangentSpar(group,x1,y1,x2,y2,thickness){
  const start=new THREE.Vector3(x1,y1,0),end=new THREE.Vector3(x2,y2,0),v=end.clone().sub(start);
  const spar=mesh(new THREE.CylinderGeometry(thickness,thickness,v.length(),6),highlight,group);
  spar.position.copy(start.add(end).multiplyScalar(.5));spar.quaternion.setFromUnitVectors(new THREE.Vector3(0,1,0),v.normalize());
}
for(const side of [-1,1]){
  const badge=new THREE.Group();world.add(badge);badge.position.x=side*1.012;badge.rotation.y=side*Math.PI*.5;
  const bezel=mesh(new THREE.TorusGeometry(.163,.008,8,80),brass,badge);
  for(let i=0;i<6;i++){
    const spoke=new THREE.Group();badge.add(spoke);spoke.rotation.z=i*Math.PI/3;
    tangentSpar(spoke,0,0,0,.133,.0065);
    for(const branch of [.067,.098])for(const x of [-1,1])tangentSpar(spoke,0,branch,x*.027,branch+.024,.004);
  }
  const stone=mesh(new THREE.OctahedronGeometry(.027),garnet,badge);stone.position.z=.011;
}

let room,poseGifts,drawGiftPasses,giftFinale;
const lights=[],snow=[];
if(!emblem){
  document.body.className='film';
  room=await placeChristmasRoom();
  if(photographed){
    scene.environmentIntensity=.42;
    for(const source of scene.children)if(source.isLight)source.intensity*=.26;
    renderer.shadowMap.enabled=true;renderer.shadowMap.type=THREE.PCFShadowMap;
  }
  poseGifts=await placeGifts(scene,params.has('giftStudy')||(!giftSelection&&!choiceScene));
  if(giftSelection)giftFinale=await (await import('./gift-finale.js')).createGiftFinale(renderer,scene.getObjectByName('claimCoupon'),params.has('giftPasses')?giftSelection:null);
  if(params.has('giftPasses')){
    drawGiftPasses=await (await import('./gift-passes.js')).loadGiftPasses(scene,poseGifts.items);
    renderer.shadowMap.enabled=false;
  }
  function lightTexture(){
    const cv=document.createElement('canvas');cv.width=cv.height=96;const ctx=cv.getContext('2d'),g=ctx.createRadialGradient(48,48,0,48,48,48);
    for(const [t,a] of [[0,.85],[.16,.60],[.55,.19],[.72,.25],[.79,.07],[1,0]])g.addColorStop(t,'rgba(255,255,255,'+a+')');
    ctx.fillStyle=g;ctx.fillRect(0,0,96,96);return new THREE.CanvasTexture(cv);
  }
  const glow=lightTexture(),hues=[0xe5a654,0xfde4ae,0xe19865,0x94aeac];
  const foil=document.createElement('canvas');foil.width=foil.height=48;
  const crystal=foil.getContext('2d'),edgeLight=crystal.createRadialGradient(24,24,0,24,24,24);
  for(const [at,alpha] of [[0,1],[.26,.94],[.56,.73],[.77,.18],[1,0]])
    edgeLight.addColorStop(at,'rgba(245,255,255,'+alpha+')');
  crystal.fillStyle=edgeLight;crystal.fillRect(0,0,48,48);
  const iceTexture=new THREE.CanvasTexture(foil);
  for(let i=0;i<54;i++){
    const direction=i%2?1:-1;
    const sprite=new THREE.Sprite(new THREE.SpriteMaterial({map:glow,color:hues[i%4],transparent:true,depthWrite:false,blending:THREE.AdditiveBlending}));
    sprite.renderOrder=-3;
    sprite.position.set(direction*(1.05+random()*4.6),(random()-.48)*4.3,-1.35-random()*3.7);
    const width=.027+Math.pow(random(),2)*.23;sprite.scale.setScalar(width);scene.add(sprite);
    lights.push({sprite,phase:random()*tau,strength:.18+random()*.5,rate:1+i%2});
  }
  // Each depth layer wraps an integer number of snow-field cycles per idle take.
  for(let layer=0;layer<3;layer++){
    const count=[210,105,42][layer],geometry=new THREE.BufferGeometry(),values=new Float32Array(count*3),seeds=[];
    for(let i=0;i<count;i++)seeds.push([random(),random(),random(),random()*tau]);
    geometry.setAttribute('position',new THREE.BufferAttribute(values,3).setUsage(THREE.DynamicDrawUsage));
    const points=new THREE.Points(geometry,new THREE.PointsMaterial({size:[.045,.059,.085][layer],map:iceTexture,color:0xecf8fa,transparent:true,opacity:[.64,.79,.71][layer],depthWrite:false}));
    points.renderOrder=layer===2?2:-2;points.frustumCulled=false;scene.add(points);snow.push({count,geometry,values,seeds,layer});
  }
}
const state={ready:false,failed:false,errors:[],backdropDigest:room?.hash,finaleArtworkDigest:giftFinale?.artworkDigest};
const photograph=photographed?await (await import('./turntable.js')).loadTurntable(scene):null;
if(photograph)world.visible=false;
async function pose(time,idlePhase,debugLayer=0){
  const idle=Number.isFinite(idlePhase),cycle=idle?idlePhase:0;
  const intro=Math.min(time,3.5),turnIn=smooth(.7,2.6,intro);
  const gather=choiceScene?(idle?0:smooth(.08,2.14,time)):smooth(3.5,6.15,time);
  const exit=choiceScene?(idle?0:smooth(1.7,3.4,time)*.45):smooth(6.15,8.05,time);
  const ornamentTime=choiceScene && idle ? giftEntryTime(cycle) : time;
  const angle=choiceScene?-tau*smooth(.08,3.05,ornamentTime):-turnIn*.42-(idle?tau*cycle:gather*tau*1.93);
  const dt=choiceScene?(idle?cycle:time/8):(idle?3.5+8*cycle:time)/8;
  world.rotation.set(emblem?-.018:.034*Math.sin(tau*dt),emblem?0:angle,emblem?0:.02*Math.sin(tau*dt+.2));
  world.position.y=emblem?-.065:.047+.028*Math.sin(tau*dt);
  if(choiceScene&&!emblem){
    // The cap hangs on the tree. Keep the eyelet in place as the globe swings
    // about it, and settle the small pendulum motion as the present opens.
    const sway=.016*Math.sin(tau*ornamentTime/8)*(1-smooth(0,1.35,ornamentTime));
    const eyelet=1.235;
    world.rotation.set(0,angle,sway,'ZXY');
    world.position.set(eyelet*Math.sin(sway),.047+eyelet*(1-Math.cos(sway)),0);
  }
  camera.position.set(0,.06,emblem?4.68:(choiceScene?6.04:6.18-.32*smooth(0,2.3,time))-exit*.11);
  camera.lookAt(0,emblem?.065:.12,0);
  renderer.setSize(innerWidth,innerHeight,false);camera.aspect=innerWidth/innerHeight;camera.updateProjectionMatrix();camera.updateMatrixWorld();
  if(tether){
    room.pose(dt,exit);
    world.updateMatrixWorld();
    const attach=room.screenPoint(.506,.118);
    const knot=world.localToWorld(new THREE.Vector3(0,1.235,0)),anchor=pointOnDepth(attach[0],attach[1],-.04,camera);
    const line=anchor.clone().sub(knot);tether.scale.y=line.length();tether.position.copy(knot).addScaledVector(line,.5);
    tether.quaternion.setFromUnitVectors(new THREE.Vector3(0,1,0),line.normalize());
  }
  edge.intensity=2.1+.35*Math.sin(tau*dt)+1.2*gather;
  if(!emblem){
    const phase=tau*dt;
    state.giftAction=poseGifts(time,idle||(!giftSelection&&choiceScene),camera,room,giftSelection);
    if(drawGiftPasses)await drawGiftPasses(time,idle||(!giftSelection&&choiceScene),camera,giftSelection);
    const releaseLight=Math.sin(Math.PI*smooth(5.85,7.65,time));
    for(const {sprite,phase:p,strength,rate} of lights){sprite.material.opacity=strength*(.83+.17*Math.cos(phase*rate+p))*(1+.65*releaseLight);}
    for(const {count,geometry,values,seeds,layer} of snow){
      for(let i=0;i<count;i++){const [u,v,z,p]=seeds[i],scroll=(v+dt*(layer===2?2:1))%1;
        // Stage the nearest snow on either side of the suspended pendant so the wordmark stays readable.
        const lane=layer===2?Math.sign(u-.5)*(.93+Math.abs(u-.5)*8.2):(u-.5)*10;
        values[3*i]=lane+.1*(layer+1)*Math.sin(phase+p)+exit*(.3+layer*.35);
        values[3*i+1]=2.8-scroll*5.6;
        values[3*i+2]=[-3.8,-1.36,1.32][layer]+z*.63;
      }
      geometry.attributes.position.needsUpdate=true;
    }
  }
  if(photograph)await photograph(world,camera,dt,debugLayer);
  renderer.render(scene,camera);
  if(giftFinale&&!idle)giftFinale.draw(time,scene,camera);
}
window.TaC9HoneySplash={state,seek:t=>pose(t)};
window.__honeyScene={idleFrame:phase=>pose(3.5,phase)};
window.exportChristmasGifts=async()=>{
  await pose(3.5);
  const {exportGifts}=await import('./export-gifts.js');
  return exportGifts(poseGifts,camera,room);
};
if(emblem&&photograph)window.inspectChristmasSnow=(seconds,layer=0)=>pose(seconds,undefined,layer);
if(params.has('giftStudy')) {
  const solid=new THREE.MeshBasicMaterial({alphaTest:.45,toneMapped:false,transparent:true,side:THREE.DoubleSide});
  solid.onBeforeCompile=shader=>{shader.fragmentShader=shader.fragmentShader.replace('#include <map_fragment>','#include <map_fragment>\ndiffuseColor.rgb=vec3(1.,0.,1.);');};
  window.inspectCouponCoverage=async(seconds,hideWall)=>{
    const gift=giftSelection||'tartan';
    const coupon=scene.getObjectByName('claimCoupon'),wall=scene.getObjectByName('frontGiftWall-'+gift),band=scene.getObjectByName('frontGiftRibbon-'+gift);
    if(!coupon||!wall||!band||wall.parent!==band.parent)throw new Error('The claim coupon or its gift front is missing');
    await pose(seconds);
    const original=coupon.material;
    // The wall's common group includes its lining, paper turnover, ribbon and folded corners.
    solid.map=original.map;coupon.material=solid;wall.parent.visible=!hideWall;
    renderer.render(scene,camera);
    if(giftFinale)giftFinale.draw(seconds,scene,camera);
    coupon.material=original;wall.parent.visible=true;
  };
}
window.exportChristmasOrnament=async()=>{
  const {GLTFExporter}=await import('three/addons/exporters/GLTFExporter.js');
  const ornament=world.clone();
  ornament.name='TaC9 Christmas ornament';
  ornament.position.set(0,0,0);ornament.rotation.set(0,0,0);ornament.scale.setScalar(1);
  ornament.userData={front:'+Z',axis:'+Y',shellRadius:1,letterCoordinates:'TEXCOORD_1 stores longitude and height; stripe = fract(4*(U-.68*V))',letterInlay:candy?'peppermint':'ruby-jade'};
  const buf=await new GLTFExporter().parseAsync(ornament,{binary:true,onlyVisible:true});
  return new Uint8Array(buf).toBase64();
};
await pose(0);state.ready=true;
