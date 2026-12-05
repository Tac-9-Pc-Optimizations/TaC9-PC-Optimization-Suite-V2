import * as THREE from 'three';

export function createViscousStreams({count,colors,sourcePools,referenceTexture,group}){
  const geometry=new THREE.CylinderGeometry(1,1,1,20,112,true);
  const starts=new Float32Array(count*3),hangs=new Float32Array(count),radii=new Float32Array(count);
  const reaches=new Float32Array(count),drains=new Float32Array(count),amounts=new Float32Array(count),phases=new Float32Array(count);
  const fluids=new Float32Array(count*4),styles=new Float32Array(count*4),surfaceRects=new Float32Array(count*4);
  const profileWidth=224,profileData=new Uint8Array(profileWidth*count*4);
  for(let i=0;i<count;i++)phases[i]=i*1.71;
  sourcePools.forEach((source,index)=>{
    const [x,y,w,h]=source.rect,iw=referenceTexture.image.width,ih=referenceTexture.image.height;
    surfaceRects.set([x/iw,1-(y+h)/ih,w/iw,h/ih],index*4);
    for(let row=0;row<profileWidth;row++){
      const q=(row+.5)/profileWidth;let span=source.spans[Math.min(h-1,Math.floor(q*h))];
      if(!span){const valid=source.spans.map((s,i)=>({s,i})).filter(r=>r.s);span=valid.reduce((a,b)=>Math.abs(b.i-q*h)<Math.abs(a.i-q*h)?b:a).s;}
      const i=(index*profileWidth+row)*4;
      profileData[i]=Math.round((span[0]+span[1])/2/w*255);profileData[i+1]=Math.round((span[1]-span[0]+1)/2/w*255);profileData[i+3]=255;
    }
  });
  const profiles=new THREE.DataTexture(profileData,profileWidth,count,THREE.RGBAFormat);
  profiles.minFilter=profiles.magFilter=THREE.LinearFilter;profiles.needsUpdate=true;
  for(const [name,array,size] of [['aStart',starts,3],['aFluid',fluids,4],['aStyle',styles,4],['aSurfaceRect',surfaceRects,4],['aAmount',amounts,1]])geometry.setAttribute(name,new THREE.InstancedBufferAttribute(array,size));
  const clock={value:0};
  const material=new THREE.MeshPhysicalMaterial({color:0xffffff,metalness:.015,roughness:.15,ior:1.47,specularIntensity:.55,clearcoat:.8,clearcoatRoughness:.075,transmission:.24,thickness:.32,attenuationColor:0xffffff,attenuationDistance:1.1,envMapIntensity:.85,transparent:true,depthWrite:false});
  material.onBeforeCompile=shader=>{
    shader.uniforms.uHoneyTime=clock;
    shader.uniforms.uHoneyReference={value:referenceTexture};shader.uniforms.uHoneyProfiles={value:profiles};
    const common=`attribute vec3 aStart;attribute vec4 aFluid,aStyle,aSurfaceRect;
      #define aHang aFluid.x
      #define aRadius aFluid.y
      #define aReach aFluid.z
      #define aDrain aFluid.w
      #define aAmount aStyle.x
      #define aPhase aStyle.y
      uniform float uHoneyTime;varying float vHoneyAmount,vHoneyAlong,vHoneyAround,vHoneyPhase,vHoneyProfile,vHoneyCut;varying vec3 vHoneyTint;varying vec4 vHoneyRect;
      vec3 honeyCurve(float t){
        float s=1.-t;vec2 direction=normalize(aStart.xy+vec2(.0001));
        vec2 turn=vec2(-direction.y,direction.x)*sin(aPhase)*.18;
        vec3 p1=aStart-vec3(0.,aHang, -.06);
        vec3 p3=vec3(direction*.72,.22),p2=p3+vec3(direction*.58+turn,-.025);
        return s*s*s*aStart+3.*s*s*t*p1+3.*s*t*t*p2+t*t*t*p3;
      }
      float honeyRadius(float t,float q){
        float distance=length(aStart.xy),wave=t*distance;
        float swell=.88+.32*sin(wave*8.-uHoneyTime*3.1+aPhase)+.10*sin(wave*19.-uHoneyTime*5.4+aPhase);
        float root=mix(.53,1.,smoothstep(0.,.16,t));
        float head=mix(sqrt(max(0.,1.-pow(smoothstep(.89,1.,q),2.))),1.,smoothstep(.8,.99,aReach));
        return aRadius*swell*root*head;
      }
    `;
    shader.vertexShader=common+shader.vertexShader;
    shader.vertexShader=shader.vertexShader.replace('#include <beginnormal_vertex>',`
      float head=max(.001,aReach),tail=min(head,smoothstep(.78,1.,aDrain)*.84);
      float honeyT=mix(tail,head,uv.y),around=uv.x*6.2831853;
      vec3 hc=honeyCurve(honeyT);
      vec3 tangent=normalize(honeyCurve(min(1.,honeyT+.001))-honeyCurve(max(0.,honeyT-.001)));
      vec3 side=normalize(cross(tangent,vec3(0.,0.,1.))),up=normalize(cross(side,tangent));
      vec3 hn=side*cos(around)+up*sin(around);
      vec3 objectNormal=hn;
    `).replace('#include <begin_vertex>',`
      vec3 transformed=hc+hn*honeyRadius(honeyT,uv.y);
      vHoneyAmount=aAmount;vHoneyAlong=honeyT*length(aStart.xy);vHoneyAround=around;vHoneyPhase=aPhase;vHoneyTint=instanceColor;
      vHoneyProfile=aStyle.z;vHoneyCut=aStyle.w;vHoneyRect=aSurfaceRect;
    `);
    shader.fragmentShader=`uniform float uHoneyTime;uniform sampler2D uHoneyReference,uHoneyProfiles;varying float vHoneyAmount,vHoneyAlong,vHoneyAround,vHoneyPhase,vHoneyProfile,vHoneyCut;varying vec3 vHoneyTint;varying vec4 vHoneyRect;\n`+shader.fragmentShader;
    shader.fragmentShader=shader.fragmentShader.replace('#include <color_fragment>',`#include <color_fragment>
      diffuseColor.a*=vHoneyAmount;if(diffuseColor.a<.015)discard;
    `).replace('#include <roughnessmap_fragment>',`#include <roughnessmap_fragment>
      roughnessFactor=clamp(roughnessFactor+.023*sin(vHoneyAlong*21.-uHoneyTime*4.+vHoneyPhase)+.01*sin(vHoneyAround*3.+vHoneyAlong*39.-uHoneyTime*6.),.065,.22);
    `).replace('#include <normal_fragment_begin>',`#include <normal_fragment_begin>
      normal=normalize(normal+vec3(.018*sin(vHoneyAlong*23.-uHoneyTime*3.+vHoneyPhase),.012*sin(vHoneyAround*3.+vHoneyAlong*17.-uHoneyTime*4.),0.));
    `).replace('#include <opaque_fragment>',`
      float peak=max(outgoingLight.r,max(outgoingLight.g,outgoingLight.b));
      float facing=clamp(dot(normal,normalize(vViewPosition)),0.,1.);
      float roundness=mix(.55,1.06,pow(facing,.65));
      outgoingLight=outgoingLight/(1.+peak*.32)*mix(vec3(1.),vHoneyTint,.94)*roundness;
      float travel=vHoneyAlong*8.-uHoneyTime*3.1+vHoneyPhase;
      float sourceQ=mix(min(.78,vHoneyCut+.055),.9,.5-.5*cos(travel));
      vec2 profile=texture2D(uHoneyProfiles,vec2(sourceQ,vHoneyProfile)).rg;
      float sourceX=profile.r+cos(vHoneyAround)*profile.g*.9;
      vec3 originalHoney=texture2D(uHoneyReference,vHoneyRect.xy+vec2(sourceX,1.-sourceQ)*vHoneyRect.zw).rgb;
      originalHoney*=mix(vec3(1.),vHoneyTint,.55);
      outgoingLight=mix(outgoingLight,originalHoney*mix(.65,1.3,pow(facing,.55)),.66);
      outgoingLight+=pow(facing,28.)*.025;
      #include <opaque_fragment>
    `);
  };
  material.customProgramCacheKey=()=> 'tac9-rounded-viscous-honey-v4-premium-surface';
  const mesh=new THREE.InstancedMesh(geometry,material,count);
  mesh.name='rounded-source-honey';mesh.frustumCulled=false;mesh.renderOrder=3.8;
  const identity=new THREE.Matrix4();
  for(let i=0;i<count;i++){mesh.setMatrixAt(i,identity);mesh.setColorAt(i,new THREE.Color(colors[i]?'#0066ff':'#ffab0b'));}
  group.add(mesh);
  function write(index,{start,hang,radius,reach,drain,amount}){
    starts.set(start.toArray(),index*3);hangs[index]=hang;radii[index]=radius;
    reaches[index]=reach;drains[index]=drain;amounts[index]=amount;
  }
  function update(time){
    clock.value=time;
    for(let i=0;i<count;i++){
      fluids.set([hangs[i],radii[i],reaches[i],drains[i]],i*4);
      styles.set([amounts[i],phases[i],(i+.5)/count,(sourcePools[i].neck[1]-sourcePools[i].rect[1])/sourcePools[i].rect[3]],i*4);
    }
    for(const key of ['aStart','aFluid','aStyle','aAmount'])geometry.attributes[key].needsUpdate=true;
  }
  return {write,update,dispose(){mesh.removeFromParent();geometry.dispose();material.dispose();profiles.dispose();}};
}
