import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';

const smooth = (a,b,x) => THREE.MathUtils.smootherstep(x,a,b);

function conductorMaterial(object) {
  const burst = Boolean(object.userData.tac9BurstTier);
  return new THREE.ShaderMaterial({
    transparent:true, depthWrite:false, blending:THREE.AdditiveBlending,
    uniforms:{uTime:{value:0},uCharge:{value:0},uAge:{value:-1},uPhase:{value:object.userData.tac9ChannelPhase||0},
      uBurst:{value:burst?1:0},uHalo:{value:object.userData.tac9BurstTier==='halo'?1:0},
      uColor:{value:new THREE.Color(object.userData.tac9ChannelColor==='blue'?'#258eff':'#ffd04c')}},
    vertexShader:`varying float vDistance; varying vec3 vNormal; varying vec3 vView;
      void main(){ vec4 p=modelViewMatrix*vec4(position,1.0); vDistance=length(position.xy);
        vNormal=normalize(normalMatrix*normal); vView=-p.xyz; gl_Position=projectionMatrix*p; }`,
    fragmentShader:`uniform float uTime,uPhase,uCharge,uAge,uBurst,uHalo; uniform vec3 uColor;
      varying float vDistance; varying vec3 vNormal; varying vec3 vView;
      void main(){
        float train=pow(.5+.5*sin(vDistance*1.5+uTime*3.8+uPhase),14.0);
        float power=.13+train*1.9+uCharge*1.5;
        float alpha=1.0;
        if(uBurst>0.5){
          float age=uAge-uPhase*.016;
          float head=2.1+max(0.0,age)*.014;
          float front=1.0-smoothstep(head-.7,head+.5,vDistance);
          float pulse=exp(-max(0.0,age-200.0)/440.0)+.85*exp(-pow((age-440.0)/110.0,2.0));
          power=4.0*front*pulse*step(0.0,age);
          alpha=mix(1.0,pow(abs(dot(normalize(vNormal),normalize(vView))),2.0)*.24,uHalo);
        }
        gl_FragColor=vec4(uColor*power,alpha);
      }`
  });
}

export function createSplashChamber({renderer,scene,camera,canvas,globe,corona}) {
  scene.background=new THREE.Color('#020406');
  scene.fog=new THREE.FogExp2('#020406',.045);
  camera.fov=38;
  camera.far=80;
  globe.position.y=corona.position.y=.32;
  const stage=new THREE.Group();
  stage.scale.setScalar(.5);
  stage.position.set(0,.32,-.82);
  scene.add(stage);
  const fill=new THREE.PointLight(0x349dff,12,12,2);
  fill.position.set(-2,2,2);scene.add(fill);
  const warm=new THREE.PointLight(0xffc64f,9,12,2);
  warm.position.set(2,-1,2);scene.add(warm);
  const materials=[],parts=[],discharges=[];
  const composer=new EffectComposer(renderer);
  const renderPass=new RenderPass(scene,camera);
  const bloom=new UnrealBloomPass(new THREE.Vector2(1,1),.8,.35,1.25);
  composer.addPass(renderPass);composer.addPass(bloom);composer.addPass(new OutputPass());
  let baseZ=7.6,age=-1,disposed=false;
  const introDuration=2400;
  let introStart=null,lastTime=0,introProgress=0,introResolved=false,resolveIntro;
  const introFinished=new Promise(resolve=>{resolveIntro=resolve;});
  const splash=canvas.closest('.boot-splash');
  const ready=new GLTFLoader().loadAsync(new URL('./assets/tac9-chamber.glb?visual=r4',import.meta.url).href).then(gltf=>{
    if(disposed) return;
    gltf.scene.traverse(object=>{
      if(object.userData.tac9Chassis) parts.push(object);
      if(object.userData.tac9Discharge) discharges.push(object);
      if(!object.isMesh) return;
      if(object.userData.tac9Channel || object.userData.tac9BurstTier){object.material=conductorMaterial(object);materials.push(object.material);}
      else {object.material.envMapIntensity=.85;}
    });
    stage.add(gltf.scene);
    canvas.dataset.tac9Chamber='blender-machined-chassis';
    canvas.dataset.tac9ChamberParts=String(parts.length);
    canvas.dataset.tac9Conductors=String(materials.length);
  }).catch(error=>{console.error('TaC9 Blender chamber:',error);canvas.dataset.tac9Chamber='fallback';});
  function resize(w,h){
    composer.setPixelRatio(Math.min(devicePixelRatio||1,1.5));
    composer.setSize(w,h);
    baseZ=Math.max(7.6,4.1/(w/h));
    camera.aspect=w/h;camera.updateProjectionMatrix();
    camera.position.set(0,.08,baseZ);camera.lookAt(0,.08,0);
  }
  function tick(time){
    lastTime=time;
    const introAge=introStart===null?0:Math.max(0,(time-introStart)*1000);
    introProgress=Math.min(1,introAge/introDuration);
    const arrival=1-smooth(0,introDuration,introAge);
    age=Number(window.TaC9VisualLightning?.cinematicAge??-1);
    const charge=age<0?.0:smooth(0,1500,age);
    const push=age<0?0:smooth(1300,4200,age);
    camera.position.set(Math.sin(time*.16)*.045*(1-push),.08+Math.sin(time*.21)*.025,baseZ+baseZ*.35*arrival-.55*charge-2.4*push);
    camera.lookAt(0,.08,0);
    for(const [index,part] of parts.entries()){
      const delay=index*55;
      const incoming=1-smooth(delay,introDuration-120+delay*.7,introAge);
      const release=Math.max(incoming,smooth(1000,4300,age));
      part.position.set(part.userData.tac9SideX*release*10,part.userData.tac9SideY*release*7,release*1.4);
    }
    for(const group of discharges) group.visible=age>1400 && age<4800;
    for(const material of materials){
      material.uniforms.uTime.value=time;
      const assemblyLight=Math.sin(Math.PI*smooth(400,introDuration,introAge))*.7;
      material.uniforms.uCharge.value=Math.max(assemblyLight,charge*(1-smooth(2600,4200,age)));
      material.uniforms.uAge.value=age<1400?-1:(age-1400)%1600;
    }
    // Keep the arriving emblem inside portrait frames while retaining the reverse-outro depth move.
    const arrivalScale=camera.aspect<.8?.35:.8;
    globe.scale.setScalar(.5*(1+arrival*arrivalScale+push*2.1));corona.scale.copy(globe.scale);
    bloom.strength=.8+charge*.24;
    fill.intensity=12+charge*18;warm.intensity=9+charge*15;
    const projected=new THREE.Vector3(0,.32,0).project(camera);
    const box=canvas.getBoundingClientRect();
    canvas.dataset.tac9EmblemCenter=`${((projected.x*.5+.5)*box.width).toFixed(1)},${((-.5*projected.y+.5)*box.height).toFixed(1)}`;
    canvas.dataset.tac9CinematicAge=String(Math.round(age));
    if(introProgress===1 && !introResolved){
      introResolved=true;
      if(splash) splash.dataset.tac9Assembly='complete';
      resolveIntro();
    }
  }
  return {ready,resize,tick,
    beginIntro(){
      if(introStart===null){
        introStart=lastTime;
        if(splash) splash.dataset.tac9Assembly='assembling';
      }
      return introFinished;
    },
    render(){
      composer.render();
      canvas.dataset.tac9Intro=introStart===null?'waiting':introResolved?'complete':'assembling';
      canvas.dataset.tac9IntroProgress=introProgress.toFixed(5);
      canvas.dataset.tac9AssemblyPose=JSON.stringify({parts:parts.map(part=>part.position.toArray()),scale:globe.scale.x,cameraZ:camera.position.z});
    },
    dispose(){disposed=true;for(const m of materials)m.dispose();bloom.dispose();composer.dispose();}};
}
