import * as THREE from 'three';
import {createSourceMasks} from './source-masks.js';
import {createViscousStreams} from './viscous-streams.js';

const smooth=(a,b,x)=>THREE.MathUtils.smootherstep(x,a,b);
const clamp=THREE.MathUtils.clamp;

export function createHoneyLiquid({texture,referenceTexture,sourcePools,anchors,screenPoint,group}) {
  const cellCount=anchors.length,burstStart=cellCount*2,count=burstStart+128;
  const geometry=new THREE.PlaneGeometry(1,1,2,128);
  const tiles=new Float32Array(count*2),phases=new Float32Array(count);
  const growth=new Float32Array(count),pools=new Float32Array(count),drains=new Float32Array(count);
  const sources=new Float32Array(count*3),pulls=new Float32Array(count);
  const widths=new Float32Array(count),heights=new Float32Array(count);
  const referenceRects=new Float32Array(count*4),maskRects=new Float32Array(count*4),cuts=new Float32Array(count);
  const states=new Float32Array(count*4),shapes=new Float32Array(count*4);
  const masks=createSourceMasks(sourcePools);
  for(let i=0;i<cellCount;i++) {
    for(const index of [i,cellCount+i]) {
      tiles[index*2]=anchors[i][2]*.5;
      tiles[index*2+1]=index<cellCount?.5:0;
      phases[index]=i*.76;
    }
    pools[i]=1;
    const source=sourcePools[i],[x,y,w,h]=source.rect;
    const iw=referenceTexture.image.width,ih=referenceTexture.image.height;
    referenceRects.set([x/iw,1-(y+h)/ih,w/iw,h/ih],i*4);
    maskRects.set(masks.rects[i],i*4);cuts[i]=(source.neck[1]-y)/h;
  }
  for(let i=0;i<128;i++) {
    tiles[(burstStart+i)*2]=(i%2)*.5;
    phases[burstStart+i]=i*.6;
  }
  for(const [name,array,size] of [
    ['aTile',tiles,2],['aPhase',phases,1],['aGrowth',growth,1],['aPool',pools,1],['aDrain',drains,1],
    ['aSource',sources,3],['aPull',pulls,1],['aWidth',widths,1],['aHeight',heights,1],
    ['aReferenceRect',referenceRects,4],['aMaskRect',maskRects,4],['aCut',cuts,1],['aState',states,4],['aShape',shapes,4]
  ])geometry.setAttribute(name,new THREE.InstancedBufferAttribute(array,size));
  const material=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,depthTest:true,side:THREE.DoubleSide,
    uniforms:{uAtlas:{value:texture},uReference:{value:referenceTexture},uMasks:{value:masks.texture},uTime:{value:0}},
    vertexShader:`attribute vec2 aTile;attribute vec3 aSource;
      attribute vec4 aReferenceRect,aMaskRect;
      attribute vec4 aState,aShape;
      #define aGrowth aState.x
      #define aPool aState.y
      #define aDrain aState.z
      #define aPull aState.w
      #define aWidth aShape.x
      #define aHeight aShape.y
      #define aCut aShape.z
      #define aPhase aShape.w
      uniform float uTime;varying vec2 vUv,vAtlas,vReferenceUv,vMaskUv;varying float vGrowth,vPool,vPhase,vDrain,vPull,vCut;
      vec3 curve(float t){
        float s=1.-t;
        vec2 direction=normalize(aSource.xy+vec2(.0001));
        vec3 p0=aSource;
        vec3 p1=aSource-vec3(0.,aHeight*.68,-.06);
        vec3 p3=vec3(direction*.72,.22);
        vec2 bend=vec2(-direction.y,direction.x)*sin(aPhase)*.18;
        vec3 p2=p3+vec3(direction*.58+bend,-.025);
        return s*s*s*p0+3.*s*s*t*p1+3.*s*t*t*p2+t*t*t*p3;
      }
      void main(){
        float q=1.-uv.y;vec3 p=position;
        float lower=smoothstep(aCut,aCut+.15,q);
        float dripStart=.7+fract(aPhase*.171)*.85;
        float feeding=smoothstep(dripStart,dripStart+1.5,uTime);
        float release=smoothstep(dripStart+1.75,dripStart+2.1,uTime);
        float dripLength=mix(.3,1.18,feeding)*(1.-release*.55);
        if(aPool>.5&&q>aCut){
          float tail=(q-aCut)/max(.01,1.-aCut);
          float pinch=exp(-pow((tail-.32)/.19,2.))*smoothstep(dripStart+1.35,dripStart+1.75,uTime)*(1.-release);
          p.x*=1.-pinch*.7;
          p.y=.5-aCut-(q-aCut)*mix(dripLength,1.,smoothstep(0.,.12,aPull));
          p.x+=sin(uTime*1.15+aPhase)*.018*tail*tail*(1.-aPull);
        }
        vec3 original=(instanceMatrix*vec4(p,1.)).xyz;
        vec4 view=modelViewMatrix*vec4(original,1.);
        vec2 liquidUv=uv;
        if(aPool>.5&&aPull>0.&&q>aCut){
          float t=clamp((q-aCut)/max(.01,1.-aCut),0.,1.);
          vec3 c=curve(t),tangent=normalize(curve(min(.999,t+.005))-curve(max(.001,t-.005)));
          vec3 normal=normalize(vec3(-tangent.y,tangent.x,0.));
          float neck=1.2+1.9*exp(-pow((q-.59)/.16,2.))+smoothstep(.7,.95,q);
          float viscous=1.+.24*sin(t*17.-uTime*.8+aPhase)+.08*sin(t*29.-uTime*1.15+aPhase);
          c+=normal*.035*sin(t*3.14159)*sin(t*9.-uTime*.65+aPhase);
          c+=normal*position.x*aWidth*neck*viscous;
          float stretch=smoothstep((1.-q)*.35,(1.-q)*.35+.65,aPull)*smoothstep(aCut,aCut+.06,q);
          view=modelViewMatrix*vec4(mix(original,c,stretch),1.);
        }
        liquidUv.x+=mix(.032,-.04,step(.25,aTile.x));
        vReferenceUv=aReferenceRect.xy+uv*aReferenceRect.zw;
        vMaskUv=aMaskRect.xy+uv*aMaskRect.zw;
        vUv=uv;vAtlas=aTile+(liquidUv*.96+.02)*.5;
        vGrowth=aGrowth;vPool=aPool;vPhase=aPhase;vDrain=aDrain;vPull=aPull;vCut=aCut;
        gl_Position=projectionMatrix*view;
      }`,
    fragmentShader:`uniform sampler2D uAtlas,uReference,uMasks;uniform float uTime;
      varying vec2 vUv,vAtlas,vReferenceUv,vMaskUv;varying float vGrowth,vPool,vPhase,vDrain,vPull,vCut;
      void main(){
        vec4 liquid=texture2D(uAtlas,vAtlas);
        if(vPool>.5)liquid=vec4(texture2D(uReference,vReferenceUv).rgb,texture2D(uMasks,vMaskUv).r);
        if(liquid.a<.02)discard;
        float q=1.-vUv.y;
        float emergence=vPool*(1.-smoothstep(1.,2.,uTime));
        float reveal=mix(vGrowth,smoothstep(q-.055,q+.055,vGrowth*1.15),emergence);
        float alpha=liquid.a;
        if(vPool>.5){
          alpha=smoothstep(.03,.95,liquid.a);
          alpha*=1.-smoothstep(.08,.65,vPull)*smoothstep(vCut-.04,vCut+.06,q);
        }
        if(vPool>.5&&vDrain>.82){
          float tail=smoothstep(.82,1.,vDrain)*.7;
          alpha*=smoothstep(tail-.035,tail+.035,q);
        }
        alpha*=reveal;if(alpha<.012)discard;
        float wet=.98+.035*sin(q*13.-uTime*2.4+vPhase)*vPool;
        float highlight=smoothstep(.45,.95,max(liquid.r,max(liquid.g,liquid.b)));
        gl_FragColor=vec4(liquid.rgb*wet*(1.+highlight*mix(.17,.2,vPull)),alpha);
      }`
  });
  const mesh=new THREE.InstancedMesh(geometry,material,count);
  mesh.frustumCulled=false;mesh.renderOrder=4;
  mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);group.add(mesh);
  const streams=createViscousStreams({count:cellCount,colors:anchors.map(a=>a[2]),sourcePools,referenceTexture,group});

  const glowGeometry=new THREE.PlaneGeometry(1,1);
  const glowColors=new Float32Array(cellCount),glowAmounts=new Float32Array(cellCount);
  anchors.forEach((a,i)=>glowColors[i]=a[2]);
  glowGeometry.setAttribute('aColor',new THREE.InstancedBufferAttribute(glowColors,1));
  glowGeometry.setAttribute('aAmount',new THREE.InstancedBufferAttribute(glowAmounts,1));
  const glowMaterial=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,blending:THREE.AdditiveBlending,
    vertexShader:`attribute float aColor,aAmount;varying vec2 vUv;varying float vColor,vAmount;
      void main(){vUv=uv;vColor=aColor;vAmount=aAmount;gl_Position=projectionMatrix*modelViewMatrix*instanceMatrix*vec4(position,1.);}`,
    fragmentShader:`varying vec2 vUv;varying float vColor,vAmount;
      void main(){
        vec2 p=vUv-.5;vec2 a=abs(p);
        float rim=max(a.x/.48,(a.y+a.x*.56)/.49);
        float mask=1.-smoothstep(.86,1.,rim);
        float reflection=exp(-dot((p-vec2(0.,-.25))*vec2(4.5,6.),(p-vec2(0.,-.25))*vec2(4.5,6.)));
        float edge=pow(smoothstep(.3,.9,rim),4.)*.003;
        vec3 color=mix(vec3(1.,.29,.005),vec3(.005,.19,1.),vColor);
        gl_FragColor=vec4(color,(reflection*.085+edge)*mask*vAmount);
      }`
  });
  const glowMesh=new THREE.InstancedMesh(glowGeometry,glowMaterial,cellCount);
  glowMesh.frustumCulled=false;glowMesh.renderOrder=3;
  glowMesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);group.add(glowMesh);
  const dummy=new THREE.Object3D();
  function write(index,position,width,height,rotation,amount) {
    dummy.position.copy(position);dummy.rotation.set(0,0,rotation);
    dummy.scale.set(Math.max(.00001,width),Math.max(.00001,height),1);
    if(amount<=.0001)dummy.scale.setScalar(.00001);
    dummy.updateMatrix();mesh.setMatrixAt(index,dummy.matrix);growth[index]=amount;
  }
  function update(age,gather,elapsed=age) {
    material.uniforms.uTime.value=elapsed;
    let remaining=0,flowCount=0;
    anchors.forEach((anchor,index)=>{
      const phase=index*.612+anchor[0]*9.6;
      const source=sourcePools[index],rect=source.mappedRect;
      const start=screenPoint(source.mappedNeck[0]/1672,source.mappedNeck[1]/941,-.065);
      const cellWidth=screenPoint(anchor[0]+anchor[3],anchor[1],-.08).distanceTo(screenPoint(anchor[0],anchor[1],-.08));
      const cavity=screenPoint(anchor[0],anchor[5],-.1);
      const cavityHeight=screenPoint(anchor[0],anchor[5]+anchor[4],-.1).distanceTo(cavity);
      const delay=(index%4)*.035,emergence=smooth(delay,delay+.72,age);
      const drain=clamp((gather-.025*(index%5))/.87,0,1);
      const fill=emergence*Math.pow(1-drain,.65)*(1-smooth(8.05,8.5,age));
      remaining+=fill;
      const center=screenPoint((rect[0]+rect[2]/2)/1672,(rect[1]+rect[3]/2)/941,-.08);
      const width=screenPoint((rect[0]+rect[2])/1672,rect[1]/941,-.08).distanceTo(screenPoint(rect[0]/1672,rect[1]/941,-.08));
      const height=screenPoint(rect[0]/1672,(rect[1]+rect[3])/941,-.08).distanceTo(screenPoint(rect[0]/1672,rect[1]/941,-.08));
      const poolWidth=width,poolHeight=height;
      // Keep the connected liquid opaque while its source recedes, rather than fading the whole stream.
      const opacity=emergence*(1-smooth(8.3,8.55,age));
      write(index,center,poolWidth,poolHeight,0,opacity);drains[index]=drain;

      dummy.position.copy(cavity);dummy.rotation.set(0,0,0);
      dummy.scale.set(cellWidth*.97,cavityHeight*.97,1);dummy.updateMatrix();
      glowMesh.setMatrixAt(index,dummy.matrix);glowAmounts[index]=fill;
      const cut=cuts[index],dripStart=.7+((index*.76*.171)%1)*.85;
      const dropAge=elapsed-dripStart-1.75,tip=center.clone();
      tip.y+=poolHeight*(.5-cut-(1-cut)*1.18);
      tip.x+=width*.018*Math.sin((dripStart+1.75)*1.15+index*.76);
      const drop=tip.clone();
      drop.y-=Math.max(0,dropAge)**2*cellWidth*1.8;
      const detached=dropAge>0&&dropAge<1.5?smooth(0,.05,dropAge)*(1-smooth(1.,1.5,dropAge))*fill:0;
      write(cellCount+index,drop,cellWidth*.22,cellWidth*(.3+Math.min(.1,Math.max(0,dropAge)*.08)),Math.sin(elapsed+phase)*.025,detached);

      // Keep the wallpaper bowl registered while the connected, rounded liquid takes over its lower drip.
      sources.set([start.x,start.y,start.z],index*3);
      widths[index]=poolWidth;heights[index]=poolHeight;
      pulls[index]=smooth(4.45+index*.007,6.15+index*.007,age);
      const radius=cellWidth*.145;
      streams.write(index,{start,hang:height*.68,radius,reach:pulls[index],drain,amount:smooth(.08,.27,pulls[index])*(1-smooth(8.25,8.55,age))});
      if(pulls[index]>.01&&age<8.6)flowCount++;
    });
    let burstCount=0;
    for(let i=0;i<128;i++) {
      const t=age-8.6-Math.floor(i/2)*.004,angle=Math.floor(i/2)*2.399963+(i%2)*.83;
      const distance=1.04+Math.max(0,t)*(1.55+(i%9)*.22);
      const position=new THREE.Vector3(Math.cos(angle)*distance,Math.sin(angle)*distance,.45+Math.max(0,t)*(.25+(i%7)*.15));
      const active=t>=0&&t<2.9,width=(.17+(i%5)*.033)*(i<32?1.22:1);
      write(burstStart+i,position,width,width*(1.65+Math.max(0,t)*.6),angle-Math.PI/2,active?1:0);
      if(active)burstCount++;
    }
    mesh.instanceMatrix.needsUpdate=true;glowMesh.instanceMatrix.needsUpdate=true;
    for(let i=0;i<count;i++){states.set([growth[i],pools[i],drains[i],pulls[i]],i*4);shapes.set([widths[i],heights[i],cuts[i],phases[i]],i*4);}
    geometry.attributes.aState.needsUpdate=geometry.attributes.aShape.needsUpdate=true;
    for(const name of ['aGrowth','aDrain','aSource','aPull','aWidth','aHeight'])geometry.attributes[name].needsUpdate=true;
    glowGeometry.attributes.aAmount.needsUpdate=true;
    streams.update(elapsed);
    return {remaining,burstCount,flowCount};
  }
  return {update,dispose(){
    geometry.dispose();material.dispose();mesh.removeFromParent();masks.texture.dispose();streams.dispose();
    glowGeometry.dispose();glowMaterial.dispose();glowMesh.removeFromParent();
  }};
}
