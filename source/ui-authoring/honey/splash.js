import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { SMAAPass } from 'three/addons/postprocessing/SMAAPass.js';
import { createHoneyLiquid } from './honey-liquid.js';
import { DURATION, storyTime, playbackTime } from './timing.js';
import { CHANNELS, CHANNEL_MASK_GLSL, createChannelDrips } from './channel-honey.js';
import { createGlassHoney, GLASS_REVEAL_START } from './glass-honey.js';
import { createGlobeHoney } from './globe-honey.js';

const canvas = document.getElementById('scene');
const fallback = document.getElementById('fallback');
const destination = document.getElementById('destination');
const timeline = document.getElementById('timeline');
const playButton = document.getElementById('play');
const params = new URLSearchParams(location.search);
const native = Boolean(window.chrome?.webview);
const testMode = params.has('test');
// High-resolution rendering is only used by the offline movie exporter.
// Customer startup continues to play video without building this WebGL scene.
const exportMode = testMode && params.get('export') === '1';
const emblemMode = params.has('emblem');
let glass = null;
if (!exportMode && !emblemMode) {
  const overlay = document.createElement('canvas');
  overlay.id = 'glassHoney';
  overlay.setAttribute('aria-hidden', 'true');
  overlay.style.cssText = 'position:absolute;inset:0;width:100%;height:100%;pointer-events:none;z-index:2';
  canvas.after(overlay);
  glass = createGlassHoney(overlay);
  glass.ready.catch(error => console.warn('Honey glass unavailable:', error));
}
const smooth = (a, b, x) => THREE.MathUtils.smootherstep(x, a, b);
const clamp = THREE.MathUtils.clamp;
const errors = [];
window.addEventListener('error', e => errors.push(String(e.message)));
window.addEventListener('unhandledrejection', e => errors.push(String(e.reason)));
document.body.classList.toggle('native', native);

let renderer, composer, bloom, environment, antialiasPass;
let started = false, ready = false, failed = false, disposed = false;
let playing = !testMode, time = 0, lastNow = 0, frame = 0, raf = 0, quality = 1;
let userPaused = false, hostReady = !native, handoffRequested = false, completed = false;
let hostWaitStarted = 0;
let renderCount = 0, renderCost = 0, lastRender = 0;
let slowFrames=0;
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(34, 1, .035, 100);
const globe = new THREE.Group();
const corona = new THREE.Group();
const liquid = new THREE.Group();
scene.add(globe, corona, liquid);
if(testMode)window.__honeyScene={scene,camera,globe,corona,liquid,channels:CHANNELS};
const energyMaterials = [];
let backdrop, backdropMaterial;
let honeyRenderer,channelDrips,letterHoney;
const durations = [];

function notify(command) { window.chrome?.webview?.postMessage({source:'tac9-honey-globe',command}); }
function setPlayIcon() {
  const paused = !playing || completed;
  playButton.setAttribute('aria-label', paused ? 'Play' : 'Pause');
  playButton.title = paused ? 'Play' : 'Pause';
  playButton.innerHTML = `<i data-lucide="${paused ? 'play' : 'pause'}"></i>`;
  window.lucide?.createIcons();
}
function revealControls() {
  document.body.classList.add('show-controls');
  clearTimeout(revealControls.timer);
  revealControls.timer = setTimeout(() => { if (playing) document.body.classList.remove('show-controls'); }, 2400);
}
function fail(error) {
  if (failed || disposed) return;
  failed = true;
  errors.push(String(error?.message || error));
  console.warn('TaC9 honey preview fallback:', error);
  canvas.style.opacity = '0';
  fallback.hidden = false;
  document.body.dataset.renderMode = 'fallback';
  ready = true;
  if (native) notify('fallback-ready');
  requestFrame();
}
function makeEnergyMaterial(object) {
  const isBlue = object.userData.tac9EnergyColor === 'blue';
  const core = object.userData.tac9EnergyTier === 'core';
  const material = new THREE.ShaderMaterial({
    transparent:true, depthWrite:false, blending:THREE.AdditiveBlending,
    uniforms:{uTime:{value:0},uCharge:{value:0},uPhase:{value:Number(object.userData.tac9ArcPhase)||0},uColor:{value:new THREE.Color(isBlue?'#159cff':'#ffc400')},uCore:{value:core?1:0}},
    vertexShader:`varying vec3 vNormal,vEye; varying float vAngle;
      void main(){vec4 p=modelViewMatrix*vec4(position,1.);vNormal=normalize(normalMatrix*normal);vEye=-p.xyz;vAngle=atan(position.y,position.x);gl_Position=projectionMatrix*p;}`,
    fragmentShader:`uniform float uTime,uPhase,uCore,uCharge; uniform vec3 uColor; varying vec3 vNormal,vEye; varying float vAngle;
      void main(){float trace=pow(.5+.5*sin(vAngle*3.-uTime*2.1+uPhase),12.);
      float edge=pow(abs(dot(normalize(vNormal),normalize(vEye))),1.5);
      float alpha=(.12+trace*.9)*mix(edge*.46,.85,uCore);
      gl_FragColor=vec4(uColor*(.65+trace*2.+uCharge*.6),alpha);}`
  });
  energyMaterials.push(material);
  return material;
}

function buildBackdrop(texture,flowTexture) {
  backdropMaterial = new THREE.ShaderMaterial({
    depthWrite:false, depthTest:false,
    uniforms:{uMap:{value:texture},uHoseMap:{value:flowTexture},uTime:{value:0},uGather:{value:0},uDive:{value:0},uFlowVisible:{value:1},uChannelA:{value:CHANNELS.map(c=>new THREE.Vector2(...c.a))},uChannelB:{value:CHANNELS.map(c=>new THREE.Vector2(...c.b))},uChannelWidths:{value:CHANNELS.map(c=>c.width)},uScreen:{value:new THREE.Vector2(1,1)},uImage:{value:new THREE.Vector2(texture.image.width,texture.image.height)}},
    vertexShader:`varying vec2 vUv; void main(){vUv=uv;gl_Position=vec4(position.xy,0.999,1.);}`,
    fragmentShader:`uniform sampler2D uMap,uHoseMap;uniform float uTime,uGather,uDive,uFlowVisible;uniform vec2 uScreen,uImage;varying vec2 vUv;
      ${CHANNEL_MASK_GLSL}
      vec4 flowingHoney(vec2 p,vec2 a,vec2 b,float color,float phase,float halfWidth){
        vec2 direction=normalize(b-a),normal=vec2(-direction.y,direction.x);
        float along=dot(p-a,direction),across=dot(p-a,normal);
        if(along< -110.||along>length(b-a)+110.||abs(across)>halfWidth)return vec4(0.);
        float clock=uTime*.78539816;
        float swell=sin(along*.009-clock+phase);
        float fold=sin(along*.024-2.*clock+phase*2.+swell*.65);
        float lane=halfWidth*(.07*swell+.045*fold);
        float radius=halfWidth*(.52+.14*swell+.07*fold);
        float crossSection=(across-lane)/radius;
        float coverage=1.-smoothstep(.94,1.,abs(crossSection));
        if(coverage<=.001)return vec4(0.);
        float depth=sqrt(max(0.,1.-crossSection*crossSection));
        vec3 normal3=normalize(vec3(normal*crossSection+direction*(.08*fold+.055*swell),depth));
        // The thicker middle absorbs more blue light in amber honey. A low studio
        // strip and a broad window reflect separately as the surface rolls.
        float lamp=dot(normal3,normalize(vec3(-.52,-.43,.74)));
        float strip=exp(-pow((lamp-.962)/.016,2.));
        float edge=pow(1.-depth,2.1);
        float t=(along+phase*137.)/236.+swell*.046+fold*.02-.035*sin(clock+phase);
        float u=clamp(.5+crossSection*.41+fold*.045,.015,.985);
        vec3 syrup=texture2D(uHoseMap,vec2((color+u)*.5,t)).rgb;
        vec3 sheen=mix(vec3(1.,.65,.22),vec3(.38,.66,1.),color);
        vec3 reflected=syrup*(.62+.35*depth)+sheen*(strip*.16+edge*.12);
        return vec4(reflected,coverage*(.89+.10*depth));
      }
      vec3 channelFlow(vec3 base,vec2 p,vec2 a,vec2 b,float color,float phase,float halfWidth,float amount){
        vec4 honey=flowingHoney(p,a,b,color,phase,halfWidth);
        return mix(base,honey.rgb,honey.a*amount);
      }
      vec3 brushedMetal(vec2 uv,vec2 pixel,vec3 base) {
        vec2 stepUV=.82/uImage;
        vec3 neighbors=texture2D(uMap,uv+vec2(stepUV.x,0.)).rgb+texture2D(uMap,uv-vec2(stepUV.x,0.)).rgb+
                       texture2D(uMap,uv+vec2(0.,stepUV.y)).rgb+texture2D(uMap,uv-vec2(0.,stepUV.y)).rgb;
        vec3 raised=clamp(base-neighbors*.25,vec3(-.035),vec3(.035));
        float metal=smoothstep(.035,.22,max(base.r,max(base.g,base.b)));
        // Lock the fine brushed finish to the photographic plate, including on a camera move.
        vec2 brush=floor(vec2(dot(pixel,vec2(.24,.97))*.23,dot(pixel,vec2(.97,-.24))*2.));
        float grain=fract(sin(dot(brush,vec2(12.9898,78.233)))*43758.5453)-.5;
        return max(vec3(0.),base*(1.+grain*metal*.075)+raised*(.26+.30*metal));
      }
      void main(){
        float screenAspect=uScreen.x/uScreen.y;float imageAspect=uImage.x/uImage.y;
        vec2 fit=screenAspect>imageAspect?vec2(1.,imageAspect/screenAspect):vec2(screenAspect/imageAspect,1.);
        vec2 centered=vUv-.5;vec2 uv=centered*fit+.5;
        vec2 tunnel=centered*(1.-uDive*.16);
        uv=mix(uv,tunnel*fit+.5,uDive*.36);
        vec2 pixel=vec2(uv.x,1.-uv.y)*uImage;
        vec3 plate=texture2D(uMap,uv).rgb;
        vec3 col=brushedMetal(uv,pixel,plate);
        float mask=troughMask(pixel)*(1.-smoothstep(.055,.12,max(plate.r,max(plate.g,plate.b))));
        float amount=uFlowVisible*smoothstep(0.,.8,uTime)*(1.-uGather)*mask;
        if(amount>.001){
          ${CHANNELS.map((c,i)=>`col=channelFlow(col,pixel,uChannelA[${i}],uChannelB[${i}],${c.color.toFixed(1)},${c.phase.toFixed(1)},uChannelWidths[${i}],amount);`).join('\n')}
        }
        float vignette=1.-smoothstep(.35,.83,length(centered))* .16;
        col*=vignette*(1.-uDive*.5);
        gl_FragColor=vec4(col,1.);
      }`
  });
  backdrop = new THREE.Mesh(new THREE.PlaneGeometry(2,2), backdropMaterial);
  backdrop.frustumCulled = false;
  backdrop.renderOrder = -1000;
  scene.add(backdrop);
  if(testMode){window.__honeyScene.backdropMaterial=backdropMaterial;window.__honeyScene.draw=()=>composer.render();window.__honeyScene.idleFrame=phase=>{time=3.5;renderScene(phase);};}
}

let anchors=[];
const temp = new THREE.Vector3();
function screenPoint(x,y,z=0) {
  const imageAspect=1672/941, aspect=camera.aspect;
  const sx=aspect>imageAspect?x:(x-.5)*imageAspect/aspect+.5;
  const sy=aspect>imageAspect?(y-.5)*aspect/imageAspect+.5:y;
  temp.set(sx*2-1,1-sy*2,.5).unproject(camera);
  const direction=temp.clone().sub(camera.position).normalize();
  return camera.position.clone().addScaledVector(direction,(z-camera.position.z)/direction.z);
}
function updateDrops(age,gather,elapsed,surfaceTime) {
  const result=honeyRenderer?.update(age,gather,elapsed,surfaceTime);
  canvas.dataset.honeyRemaining=(result?.remaining||0).toFixed(3);
  canvas.dataset.flowDrops=String(result?.flowCount||0);
  canvas.dataset.channelDrips=String(channelDrips?.update(elapsed,gather)||0);
}

function resize() {
  if(!renderer||disposed)return;
  const width=innerWidth,height=innerHeight;
  camera.aspect=width/height;camera.updateProjectionMatrix();
  const maxPixels=exportMode?8_294_400:2_073_600;
  const pixelRatio=Math.min(devicePixelRatio||1,exportMode?2:1.5,Math.sqrt(maxPixels/(width*height)))*quality;
  renderer.setPixelRatio(pixelRatio);renderer.setSize(width,height,false);
  composer?.setPixelRatio(pixelRatio);composer?.setSize(width,height);
  if(testMode){canvas.dataset.renderWidth=String(canvas.width);canvas.dataset.renderHeight=String(canvas.height);canvas.dataset.offlineExport=String(exportMode);}
  backdropMaterial?.uniforms.uScreen.value.set(width,height);
  renderScene();
}
function cameraBase() { return Math.max(7.3,4.55/camera.aspect); }
function renderScene(idlePhase) {
  if(!ready||disposed)return;
  const idle=Number.isFinite(idlePhase),motionTime=idle?time+idlePhase*8:time;
  // Spin and falling honey move forward. Reflections sway about their entry
  // phase so the same photographed surface meets itself at the loop boundary.
  const turn=idle?idlePhase*Math.PI*2:0;
  const swing=Math.sin(turn)/(2*Math.PI);
  const surfaceTime=idle?time+8*swing:time;
  const phaseClock=period=>idle?time+period*idlePhase+(8-period)*swing:time;
  const lightTime=phaseClock(3*2*Math.PI/2.1);
  const age=storyTime(time);
  const arrive=emblemMode?1:smooth(0,1.65,age), gather=emblemMode?0:smooth(4.4,8.25,age), dive=emblemMode?0:smooth(10.2,13.25,age);
  const burst=emblemMode?0:smooth(8.6,9.4,age)*(1-smooth(9.4,11.8,age));
  const settling=1-arrive;
  camera.position.set(0,0,emblemMode?Math.max(5.1,3.5/camera.aspect):cameraBase()*(1-dive*.965)+settling*.85);
  camera.lookAt(0,0,0);camera.updateMatrixWorld();
  const scale=.98+arrive*.02+dive*.35+burst*.12;
  globe.scale.setScalar(scale);corona.scale.setScalar(scale);
  const spinStart=playbackTime(4.4),spinEnd=playbackTime(8.6),brakeEnd=playbackTime(10.2);
  const spinTime=clamp(time-spinStart,0,spinEnd-spinStart),peakSpeed=10;
  const acceleration=(peakSpeed-.78)/(spinEnd-spinStart);
  // Give the seated name a readable front-facing beat, then smoothly join the
  // slow rotation before the native-ready acceleration.
  const hold=.62,ramp=1.24;
  const turnIn=clamp((time-hold)/ramp,0,1);
  const openingTravel=ramp*(turnIn**3-.5*turnIn**4)+Math.max(0,time-hold-ramp);
  const endAngle=-(spinEnd-hold-ramp/2)*.78-.5*acceleration*(spinEnd-spinStart)**2;
  const targetAngle=Math.round((endAngle-peakSpeed*(brakeEnd-spinEnd)*.5)/(Math.PI*2))*Math.PI*2;
  const brakeDuration=brakeEnd-spinEnd;
  let angle=-openingTravel*.78-.5*acceleration*spinTime**2,speed=.78*(turnIn*turnIn*(3-2*turnIn))+acceleration*spinTime;
  if(time>spinEnd){
    const brake=clamp((time-spinEnd)/brakeDuration,0,1);
    const distance=endAngle-targetAngle;
    const travel=(3*brake**2-2*brake**3)*distance+(brake-2*brake**2+brake**3)*peakSpeed*brakeDuration;
    angle=endAngle-travel;
    speed=Math.max(0,6*brake*(1-brake)*distance/brakeDuration+(1-4*brake+3*brake**2)*peakSpeed);
  }
  const centered=smooth(8.6,10.2,age);
  if(emblemMode){angle=0;speed=0;}
  if(idle){angle-=idlePhase*Math.PI*2;speed=Math.PI/4;}
  globe.rotation.set(emblemMode?0:-.035*(1-centered),angle,0);
  corona.rotation.z=-time*.22-spinTime*spinTime*.055;
  globe.position.y=corona.position.y=emblemMode?0:.018*Math.sin(time*.8)*(1-centered);
  letterHoney?.update(motionTime);
  for(const material of energyMaterials) {material.uniforms.uTime.value=lightTime;material.uniforms.uCharge.value=gather;}
  if(backdropMaterial) {
    backdropMaterial.uniforms.uTime.value=motionTime;
    backdropMaterial.uniforms.uGather.value=gather;
    backdropMaterial.uniforms.uDive.value=dive;
  }
  if(!failed) {
    updateDrops(age,gather,motionTime,surfaceTime);
    const before=performance.now();
    if(composer)composer.render();else renderer.render(scene,camera);
    const cost=performance.now()-before;
    renderCost+=cost;renderCount++;
    durations.push(cost);if(durations.length>120)durations.shift();
    if(!testMode&&renderCount===45&&renderCost/renderCount>27&&quality===1) {
      if(bloom)bloom.enabled=false;
    }
    if(!testMode&&renderCount===150&&durations.reduce((a,b)=>a+b,0)/durations.length>45&&quality===1){
      quality=.85;
      queueMicrotask(resize);
    }
  }
  const fade=emblemMode||exportMode?0:smooth(GLASS_REVEAL_START,GLASS_REVEAL_START+.62,time);
  canvas.style.opacity=String(1-fade);
  destination.style.opacity=String(fade);
  fallback.style.opacity=String(1-fade);
  canvas.dataset.phase=age<1.65?'arrival':age<4.4?'honey':age<8.6?'gather':age<10.2?'burst':age<13.25?'enter':'complete';
  canvas.dataset.spinSpeed=speed.toFixed(3);
  canvas.dataset.channelFlow='continuously-fed-honey-surface';
  canvas.dataset.cellAlignment='six-edge-outline-fit';
  canvas.dataset.burstDrops=String(glass?.draw(time) || 0);
  canvas.dataset.frontCentered=String((emblemMode||age>=10.2)&&Math.abs(Math.sin(angle/2))<.00001);
  canvas.dataset.storyTime=age.toFixed(3);
  canvas.dataset.frames=String(++frame);
  canvas.dataset.time=time.toFixed(3);
  canvas.dataset.globeRotation=globe.rotation.y.toFixed(5);
  canvas.dataset.quality=String(quality);
  timeline.value=String(time);
}
function finish() {
  completed=true;playing=false;setPlayIcon();notify('handoff-complete');
  window.dispatchEvent(new CustomEvent('tac9-splash-complete'));
  if(!native&&!testMode) {
    revealControls();
  }
}
function animate(now) {
  raf=0;
  if(disposed||document.hidden||!ready)return;
  if(playing&&!completed) {
    const delta=lastNow?Math.max(0,(now-lastNow)/1000):0;
    if(!testMode&&delta>0){
      slowFrames=delta>.04?slowFrames+1:Math.max(0,slowFrames-1);
      if(slowFrames>=30&&bloom)bloom.enabled=false;
      if(slowFrames>=90&&delta>.08&&quality===1){quality=.85;queueMicrotask(resize);}
    }
    const age=storyTime(time);
    if(native&&!hostReady&&age>=8.35) {
      if(!hostWaitStarted)hostWaitStarted=now;
      if(now-hostWaitStarted>6500){hostReady=true;notify('handoff-timeout');}
    }
    const waitForHost=native&&!hostReady&&age>=8.35;
    if(!waitForHost)time=Math.min(native&&!hostReady?playbackTime(8.35):DURATION,time+delta);
    if(age>=8.1&&!handoffRequested) {handoffRequested=true;notify('handoff-request');}
    if(now-lastRender>=(1000/60)-.7) {renderScene();lastRender=now;}
    if(time>=DURATION)finish();
  }
  lastNow=now;
  if(playing&&!completed)requestFrame();
}
function requestFrame() {if(!raf&&!disposed&&!document.hidden)raf=requestAnimationFrame(animate);}
function replay() {
  time=0;lastNow=0;completed=false;handoffRequested=false;
  hostReady=!native;hostWaitStarted=0;playing=true;userPaused=false;setPlayIcon();renderScene();requestFrame();
}
function setPaused(value) {
  playing=!value;userPaused=value;lastNow=0;setPlayIcon();
  if(playing&&completed)replay();else requestFrame();
}
function seek(value) {
  time=clamp(Number(value),0,DURATION);
  completed=false;playing=false;userPaused=true;lastNow=0;renderScene();setPlayIcon();
}
window.TaC9HoneySplash={
  replay,seek,seekStage:stage=>seek(playbackTime(stage)),pause:()=>setPaused(true),play:()=>setPaused(false),
  desktopReady(){hostReady=true;requestFrame();},
  stop(){disposed=true;playing=false;cancelAnimationFrame(raf);glass?.dispose();honeyRenderer?.dispose();channelDrips?.dispose();letterHoney?.dispose();antialiasPass?.dispose();composer?.dispose();renderer?.dispose();environment?.dispose();},
  get state(){return {ready,failed,time,duration:DURATION,storyTime:storyTime(time),autoReplay:false,phase:canvas.dataset.phase,frames:frame,playing,completed,globeRotation:globe.rotation.y,quality,errors:[...errors],meanRenderMs:durations.length?durations.reduce((a,b)=>a+b,0)/durations.length:0};}
};
document.getElementById('replay').addEventListener('click',()=>{replay();revealControls();});
playButton.addEventListener('click',()=>{setPaused(playing);revealControls();});
timeline.addEventListener('input',()=>{seek(timeline.value);revealControls();});
document.getElementById('fullscreen').addEventListener('click',async()=>{
  try {if(document.fullscreenElement)await document.exitFullscreen();else await document.documentElement.requestFullscreen();}catch{}
});
document.addEventListener('pointermove',revealControls,{passive:true});
document.addEventListener('pointerdown',revealControls,{passive:true});
document.addEventListener('keydown',e=>{
  if(e.target.matches('input,button'))return;
  if(e.code==='Space'){e.preventDefault();setPaused(playing);revealControls();}
  if(e.code==='KeyR'){replay();revealControls();}
  if(e.code==='Escape'){setPaused(true);notify('dismiss');revealControls();}
});
document.addEventListener('visibilitychange',()=>{lastNow=0;if(document.hidden){cancelAnimationFrame(raf);raf=0;}else if(playing&&!userPaused)requestFrame();});
addEventListener('resize',resize);
canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();fail(new Error('WebGL context lost'));});
window.lucide?.createIcons();
if(!native)revealControls();

async function initialize() {
  const loader=new THREE.TextureLoader();
  const design=await fetch('./assets/design.json').then(r=>{if(!r.ok)throw new Error('Splash design unavailable');return r.json();});
  renderer=new THREE.WebGLRenderer({canvas,alpha:true,antialias:true,powerPreference:'high-performance',preserveDrawingBuffer:testMode});
  renderer.outputColorSpace=THREE.SRGBColorSpace;
  renderer.toneMapping=THREE.ACESFilmicToneMapping;renderer.toneMappingExposure=1.05;
  renderer.setClearColor('#030405',1);
  const pmrem=new THREE.PMREMGenerator(renderer);
  const room=new RoomEnvironment();environment=pmrem.fromScene(room,.025);room.dispose();pmrem.dispose();
  scene.environment=environment.texture;scene.environmentIntensity=.7;
  scene.add(new THREE.HemisphereLight(0xe9f0ff,0x151515,1.4));
  const key=new THREE.DirectionalLight(0xffffff,3.1);key.position.set(-2,4,5);scene.add(key);
  const blueLight=new THREE.PointLight(0x138eff,20,16,2);blueLight.position.set(-3,1,2.5);scene.add(blueLight);
  const goldLight=new THREE.PointLight(0xffbd2b,14,16,2);goldLight.position.set(3,-1,2);scene.add(goldLight);
  composer=new EffectComposer(renderer);composer.addPass(new RenderPass(scene,camera));
  bloom=new UnrealBloomPass(new THREE.Vector2(1,1),.24,.38,1.4);composer.addPass(bloom);
  antialiasPass=new SMAAPass();composer.addPass(antialiasPass);composer.addPass(new OutputPass());
  const background=await loader.loadAsync('./assets/'+design.background);background.colorSpace=THREE.SRGBColorSpace;
  const flowTexture=await loader.loadAsync('./assets/syrup-optics.webp');flowTexture.colorSpace=THREE.SRGBColorSpace;
  flowTexture.wrapT=THREE.MirroredRepeatWrapping;
  flowTexture.anisotropy=Math.min(8,renderer.capabilities.getMaxAnisotropy());
  buildBackdrop(background,flowTexture);
  canvas.dataset.staticHoney='none';
  const cells=await fetch('./assets/'+design.cells).then(r=>{if(!r.ok)throw new Error('Cavity calibration unavailable');return r.json();});
  anchors=cells.anchors;
  const referenceTexture=await loader.loadAsync('./assets/'+design.liquid);referenceTexture.colorSpace=THREE.SRGBColorSpace;
  referenceTexture.anisotropy=Math.min(8,renderer.capabilities.getMaxAnisotropy());
  const reservoirTexture=await loader.loadAsync('./assets/reservoir-cycles.webp');
  reservoirTexture.colorSpace=THREE.SRGBColorSpace;
  reservoirTexture.anisotropy=referenceTexture.anisotropy;
  honeyRenderer=createHoneyLiquid({referenceTexture,opticalTexture:flowTexture,reservoirTexture,backgroundTexture:background,sourcePools:cells.sources,anchors,screenPoint,group:liquid});
  channelDrips=createChannelDrips({opticalTexture:flowTexture,screenPoint,group:liquid});
  if(emblemMode){liquid.visible=false;backdropMaterial.uniforms.uFlowVisible.value=0;}
  canvas.dataset.honeySource='high-resolution-matched-honey';
  canvas.dataset.honeyResolution=referenceTexture.image.width+'x'+referenceTexture.image.height;
  canvas.dataset.dripConnection='continuous-cell-outlet';
  canvas.dataset.honeycombCount=String(anchors.length);
  canvas.dataset.suctionMode='rounded-refractive-source-honey';
  const gltf=await new GLTFLoader().loadAsync('./assets/tac9-globe-studio.glb');
  const model=gltf.scene;
  const [texture,sockets,tipUnderlay,originalGlobe,replacementMask]=await Promise.all([
    design.globe,'globe-suite-sockets.png','globe-suite-drip-underlay.png','globe-emblem-honey-centered.png','globe-suite-replacement-mask.png'
  ].map(name=>loader.loadAsync('./assets/'+name)));
  canvas.dataset.designBase=design.reference;
  canvas.dataset.globeArtwork=design.globe;
  for(const layer of [texture,sockets,tipUnderlay,originalGlobe]){
    layer.colorSpace=THREE.SRGBColorSpace;layer.flipY=false;layer.anisotropy=referenceTexture.anisotropy;
  }
  replacementMask.flipY=false;
  replacementMask.anisotropy=texture.anisotropy;
  model.updateMatrixWorld(true);
  const outer=[],caps=[];
  model.traverse(object=>{
    if(!object.isMesh)return;
    if(object.userData.tac9EnergyTier) {
      object.material=makeEnergyMaterial(object);
      object.renderOrder=object.userData.tac9EnergyTier==='core'?23:22;
      if(object.userData.tac9EnergyOuter)outer.push(object);
    }else{
      object.material=object.material.clone();object.material.envMapIntensity=.45;
      if(object.userData.tac9LetterRelief) {
        object.visible=false;
      }else if(object.material.name.includes('artwork')||object.material.name.includes('graphite shell')) {
        const previous=object.material;
        const nativeCap=previous.name.includes('curved artwork');
        object.material=new THREE.MeshBasicMaterial({name:previous.name,map:nativeCap?texture:previous.map,color:0xffffff});
        if(nativeCap)caps.push(object);
      }
      if(object.material.map)object.material.map.anisotropy=texture.anisotropy;
    }
  });
  const relief=await fetch('./assets/globe-suite-relief.json').then(r=>{if(!r.ok)throw Error('Letter tip registration unavailable');return r.json();});
  letterHoney=createGlobeHoney({metadata:relief,artwork:texture,sockets,underlay:tipUnderlay,source:originalGlobe,mask:replacementMask,caps});
  if(testMode)window.__honeyScene.globeHoney=letterHoney;
  const content=new THREE.Group();content.add(model);content.scale.setScalar(.5);globe.add(content);
  const outerGroup=new THREE.Group();outerGroup.scale.setScalar(.5);corona.add(outerGroup);
  for(const object of outer){const transform=object.matrixWorld.clone();object.removeFromParent();transform.decompose(object.position,object.quaternion,object.scale);outerGroup.add(object);}
  canvas.dataset.globeSource='original-tac9-blender-glb';
  canvas.dataset.globeHoney='animated-original-letter-tips';
  canvas.dataset.globeTitle='TaC-_-9 SUITE';
  canvas.dataset.preview=emblemMode?'front-facing-emblem':'full-splash';
  document.body.dataset.renderMode='webgl';
  ready=true;started=true;resize();renderScene();notify('scene-ready');setPlayIcon();requestFrame();
}
initialize().catch(fail);
setTimeout(()=>{if(!ready&&!disposed)fail(new Error('Bounded asset-loading timeout'));},20000);
