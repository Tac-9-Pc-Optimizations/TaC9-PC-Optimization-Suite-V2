import * as THREE from 'three';

export const finaleTiming={startsAt:1.23,fullAt:2.80,starAt:3.10,homeAt:3.55};
const names=['christmas-claim-room.webp','christmas-claim-lights.webp','christmas-claim-star.webp'];

async function registerWideShotGifts(photo,selection){
  const response=await fetch('/gift-passes/gifts.json');
  if(!response.ok)throw new Error('Missing wide-shot gift registration');
  const manifest=await response.json();
  const finalRoom=document.createElement('canvas');
  finalRoom.width=photo.naturalWidth;finalRoom.height=photo.naturalHeight;
  const ctx=finalRoom.getContext('2d');
  ctx.drawImage(photo,0,0);
  const scale=.57,ids=['claret','evergreen','tartan'];
  const anchors=[[.403,.895],[.594,.889],[.499,.932]];
  for(const [i,id] of ids.entries()){
    const pose=new Image();
    pose.src='/gift-passes/'+i+'/pose-'+(selection===id?'48':'00')+'.png';
    await pose.decode();
    const {origin,region}=manifest.gifts[i];
    const left=anchors[i][0]+scale*(region[0]/manifest.width-origin[0]);
    const top=anchors[i][1]+scale*(region[1]/manifest.height-origin[1]);
    ctx.drawImage(pose,left*finalRoom.width,top*finalRoom.height,
      (region[2]-region[0])/manifest.width*scale*finalRoom.width,
      (region[3]-region[1])/manifest.height*scale*finalRoom.height);
  }
  return finalRoom;
}

export async function createGiftFinale(renderer,ticket,selection){
  const digestParts=[],maps=[];
  for(const name of names){
    const response=await fetch('/'+name);
    if(!response.ok)throw new Error('Missing gift finale artwork: '+name);
    const bytes=await response.arrayBuffer();digestParts.push(new TextEncoder().encode(name),bytes);
    const img=new Image();img.src=URL.createObjectURL(new Blob([bytes],{type:'image/webp'}));
    await img.decode();
    const asset=name===names[0] && selection ? await registerWideShotGifts(img,selection) : img;
    const map=new THREE.Texture(asset);map.colorSpace=THREE.SRGBColorSpace;map.needsUpdate=true;maps.push(map);
  }
  const digest=await crypto.subtle.digest('SHA-256',await new Blob(digestParts).arrayBuffer());
  const artworkDigest=Array.from(new Uint8Array(digest),v=>v.toString(16).padStart(2,'0')).join('');
  const screen=new THREE.Scene(),orthographic=new THREE.Camera();
  const uniform={room:{value:maps[0]},lights:{value:maps[1]},star:{value:maps[2]},clock:{value:0}};
  const layer=new THREE.ShaderMaterial({
    uniforms:uniform,transparent:true,depthTest:false,depthWrite:false,toneMapped:false,
    vertexShader:`varying vec2 tex;void main(){tex=uv;gl_Position=vec4(position.xy,0.,1.);}`,
    fragmentShader:`uniform sampler2D room,lights,star;uniform float clock;varying vec2 tex;
      float noise(vec2 p){return fract(sin(dot(p,vec2(31.731,77.119)))*43758.5453);}
      float snow(vec2 uv,float cells,float rate,float seed) {
        vec2 p=uv*vec2(1.77778,1.)*cells+vec2(clock*.23,clock*rate)+seed;
        vec2 cell=floor(p);float rand=noise(cell+seed);
        vec2 center=vec2(.18+.64*noise(cell+9.2),.2+.6*rand);
        center.x+=.095*sin(clock*1.4+rand*32.);
        vec2 d=fract(p)-center;float a=atan(d.y,d.x)+rand*6.28;
        float radius=mix(.012,.045,rand),lim=radius*(.58+.42*pow(abs(cos(3.*a)),5.));
        return (1.-smoothstep(lim*.32,lim+.006,length(d)))*smoothstep(.46,.9,rand);
      }
      void main(){
        float veil=smoothstep(1.23,2.80,clock);
        // A slow push into the second room; all three photographic exposures
        // share exactly the same transform so the bulbs stay on their branches.
        float zoom=1.+.045*smoothstep(1.23,3.50,clock);
        vec2 uv=vec2(.5,.53)+(tex-vec2(.5,.53))/zoom;
        vec3 plate=texture2D(room,uv).rgb;
        float front=mix(-.08,1.15,smoothstep(1.43,2.94,clock));
        float cascade=1.-smoothstep(front-.13,front+.06,uv.y);
        float shimmer=.92+.08*sin(clock*4.1+uv.x*23.+uv.y*18.);
        vec3 bulbs=texture2D(lights,uv).rgb*cascade*shimmer;
        float starStrength=smoothstep(2.46,3.10,clock);
        vec3 crown=texture2D(star,uv).rgb*starStrength;
        vec3 lit=1.-(1.-plate)*(1.-min(vec3(1.),1.55*bulbs))*(1.-min(vec3(1.),1.35*crown));
        float flakes=(.48*snow(uv,18.,.72,11.)+.65*snow(uv,10.,.98,54.))*smoothstep(1.56,2.76,clock);
        gl_FragColor=vec4(mix(lit,vec3(.83,.91,1.),flakes),veil);
        #include <colorspace_fragment>
      }`
  });
  const quad=new THREE.Mesh(new THREE.PlaneGeometry(2,2),layer);
  quad.frustumCulled=false;screen.add(quad);
  const ticketLayer=7;ticket.layers.enable(ticketLayer);
  function draw(time,scene,camera){
    if(time<=finaleTiming.startsAt)return;
    const autoClear=renderer.autoClear,mask=camera.layers.mask;
    try{
      renderer.autoClear=false;uniform.clock.value=time;
      renderer.render(screen,orthographic);
      // The original gift wall and ticket still occupy the actual depth buffer.
      // Render only the same ticket again over the new photographic plate.
      camera.layers.set(ticketLayer);renderer.render(scene,camera);
    }finally{camera.layers.mask=mask;renderer.autoClear=autoClear;}
  }
  return {draw,artworkDigest};
}
