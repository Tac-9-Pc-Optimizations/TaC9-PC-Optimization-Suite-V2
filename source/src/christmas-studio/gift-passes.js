import * as THREE from 'three';
import {giftCues,giftIds} from './gifts.js';

export async function loadGiftPasses(scene,items){
  const response=await fetch('/gift-passes/gifts.json');
  if(!response.ok)throw new Error('Missing registered Cycles gift poses');
  const manifest=await response.json();
  if(manifest.frames!==49||manifest.fps!==60||manifest.materials<45||manifest.gifts.length!==3)
    throw new Error('Unexpected Cycles gift manifest');
  const loader=new THREE.TextureLoader(),depthOnly=new THREE.MeshBasicMaterial({colorWrite:false,side:THREE.DoubleSide});
  const plates=items.map(({root},i)=>{
    // Keep the actual opaque paper wall, lid and ribbons in the depth buffer as the ticket exits.
    root.traverse(obj=>{
      if(!obj.isMesh)return;
      const material=Array.isArray(obj.material)?obj.material[0]:obj.material;
      if(material.isShadowMaterial||material.isMeshBasicMaterial||material.transparent){obj.visible=false;return;}
      obj.material=depthOnly;obj.castShadow=false;obj.receiveShadow=false;
    });
    const shader=new THREE.ShaderMaterial({
      transparent:true,depthTest:false,depthWrite:false,toneMapped:false,
      uniforms:{bounds:{value:new THREE.Vector4()},a:{value:null},b:{value:null},f:{value:0}},
      vertexShader:`uniform vec4 bounds;varying vec2 vUv;void main(){vUv=uv;vec2 p=mix(bounds.xy,bounds.zw,uv);gl_Position=vec4(2.*p-1.,0.,1.);}`,
      fragmentShader:`uniform sampler2D a,b;uniform float f;varying vec2 vUv;void main(){
        vec4 p=texture2D(a,vUv),q=texture2D(b,vUv);float alpha=mix(p.a,q.a,f);if(alpha<.0001)discard;
        gl_FragColor=vec4(mix(p.rgb*p.a,q.rgb*q.a,f)/alpha,alpha);
        #include <colorspace_fragment>
      }`
    });
    const card=new THREE.Mesh(new THREE.PlaneGeometry(2,2),shader);card.frustumCulled=false;
    card.renderOrder=1.2+.045*i;scene.add(card);
    const cache=new Map();
    async function texture(n){
      if(cache.has(n)){const tex=cache.get(n);cache.delete(n);cache.set(n,tex);return tex;}
      const tex=await loader.loadAsync('/gift-passes/'+i+'/pose-'+String(n).padStart(2,'0')+'.png');
      tex.colorSpace=THREE.SRGBColorSpace;tex.anisotropy=4;cache.set(n,tex);return tex;
    }
    return async function draw(time,idle,camera,selection){
      const cue=selection ? .45 : giftCues[i];
      const pos=idle||(selection&&selection!==giftIds[i])?0:THREE.MathUtils.clamp((time-cue)*manifest.fps,0,48);
      const n=Math.floor(pos),frac=pos-n,a=await texture(n),b=frac>.00001?await texture(n+1):a;
      const reg=manifest.gifts[i],origin=root.position.clone().project(camera);
      const depth=root.position.clone().applyMatrix4(camera.matrixWorldInverse).z,scale=reg.depth/depth;
      const u=(origin.x+1)/2,v=(1-origin.y)/2,[x,y,r,bot]=reg.region,[u0,v0]=reg.origin;
      shader.uniforms.bounds.value.set(u+(x/manifest.width-u0)*scale,1-v-(bot/manifest.height-v0)*scale,u+(r/manifest.width-u0)*scale,1-v-(y/manifest.height-v0)*scale);
      shader.uniforms.a.value=a;shader.uniforms.b.value=b;shader.uniforms.f.value=frac;
      while(cache.size>4){const [key,unused]=cache.entries().next().value;unused.dispose();cache.delete(key);}
    };
  });
  const coupon=scene.getObjectByName('claimCoupon');
  if(coupon){coupon.material.transparent=true;coupon.material.depthWrite=false;coupon.renderOrder=4;}
  return (time,idle,camera,selection)=>Promise.all(plates.map(draw=>draw(time,idle,camera,selection)));
}
