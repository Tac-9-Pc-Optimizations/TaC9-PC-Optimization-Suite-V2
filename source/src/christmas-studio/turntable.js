// Offline reconstruction of the Cycles turntable. Only adjacent photographed angles are sampled.
import * as THREE from 'three';
import { snowInlay } from './snow-inlay.js';

export async function loadTurntable(scene) {
  const response=await fetch('/turntable/turntable.json');
  if(!response.ok)throw new Error('Missing Cycles turntable metadata');
  const meta=await response.json();
  if(!Number.isInteger(meta.count)||meta.count<2||!(meta.spanY>0)||!Number.isFinite(meta.centerY)||!meta.maskPattern?.includes('{index:04d}'))
    throw new Error('Invalid Cycles turntable metadata');
  const cache=new Map(), loader=new THREE.TextureLoader();
  const width=meta.spanY*meta.width/meta.height;
  const material=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,toneMapped:false,
    uniforms:{
      first:{value:null},second:{value:null},firstMask:{value:null},secondMask:{value:null},
      phase:{value:0},clock:{value:0},yaw:{value:0},debugLayer:{value:0},
      span:{value:new THREE.Vector2(width,meta.spanY)},centerY:{value:meta.centerY},
      angleStep:{value:2*Math.PI*(meta.direction||1)/meta.count}
    },
    vertexShader:`varying vec2 texUV;void main(){texUV=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
    fragmentShader:`
      varying vec2 texUV;
      uniform sampler2D first,second,firstMask,secondMask;
      uniform float phase,clock,yaw,centerY,angleStep;uniform int debugLayer;uniform vec2 span;
      ${snowInlay}
      void main(){
        // A raised letter moves about 13 pixels between adjacent 2K plates.
        // Sample the same point on the rotating sphere before blending light.
        vec2 point=(texUV-.5)*span+vec2(0.,centerY);
        float depth=sqrt(max(0.,1.-dot(point,point)));
        float edge=smoothstep(.03,.24,depth);
        float before=-phase*angleStep, after=(1.-phase)*angleStep;
        vec2 uvA=texUV+vec2(edge*(point.x*(cos(before)-1.)+depth*sin(before))/span.x,0.);
        vec2 uvB=texUV+vec2(edge*(point.x*(cos(after)-1.)+depth*sin(after))/span.x,0.);
        vec4 a=texture2D(first,uvA),b=texture2D(second,uvB);
        float alpha=mix(a.a,b.a,phase);
        if(alpha<.0001)discard;
        // Textures are sRGB-decoded by the sampler. Interpolate coverage and radiance independently.
        vec3 lit=mix(a.rgb*a.a,b.rgb*b.a,phase)/alpha;
        // Conservative coverage prevents flakes leaking through moving strokes during angular interpolation.
        float ma=texture2D(firstMask,uvA).r,mb=texture2D(secondMask,uvB).r;
        float visible=mix(ma,mb,phase)*mix(1.,min(ma,mb),4.*phase*(1.-phase));
        if(debugLayer==2)lit=vec3(visible);
        else if(debugLayer==0)lit=fallingIce(lit,point,yaw,clock,visible);
        gl_FragColor=vec4(lit,alpha);
        #include <colorspace_fragment>
      }`
  });
  const plane=new THREE.Mesh(new THREE.PlaneGeometry(width,meta.spanY),material);
  plane.renderOrder=1;scene.add(plane);
  async function texture(i){
    if(cache.has(i)){
      const found=cache.get(i);cache.delete(i);cache.set(i,found);return found;
    }
    const index=String(i).padStart(4,'0');
    const [color,mask]=await Promise.all([
      loader.loadAsync('/turntable/frame-'+index+'.png'),
      loader.loadAsync('/turntable/'+meta.maskPattern.replace('{index:04d}',index))
    ]);
    color.colorSpace=THREE.SRGBColorSpace;
    color.anisotropy=4;mask.anisotropy=4;
    const pair={color,mask};cache.set(i,pair);return pair;
  }
  return async function draw(world,camera,clock,debugLayer=0){
    const degrees=world.rotation.y*180/Math.PI;
    const theta=((degrees-(meta.firstYawDeg||0))*(meta.direction||1)%360+360)%360;
    const pos=theta*meta.count/360,i=Math.floor(pos),j=(i+1)%meta.count;
    const a=await texture(i);
    const b=pos-i<1e-6?a:await texture(j);
    const u=material.uniforms;
    u.first.value=a.color;u.second.value=b.color;u.firstMask.value=a.mask;u.secondMask.value=b.mask;
    u.phase.value=pos-i;u.yaw.value=degrees/360;u.clock.value=clock;u.debugLayer.value=debugLayer;
    plane.position.copy(world.position);plane.rotation.z=world.rotation.z;
    const perspective=1/Math.sqrt(1-1/(camera.position.z*camera.position.z));
    plane.scale.setScalar(perspective);
    plane.position.x-=Math.sin(plane.rotation.z)*meta.centerY*perspective;
    plane.position.y+=Math.cos(plane.rotation.z)*meta.centerY*perspective;
    while(cache.size>7){const [old,pair]=cache.entries().next().value;pair.color.dispose();pair.mask.dispose();cache.delete(old);}
  };
}
