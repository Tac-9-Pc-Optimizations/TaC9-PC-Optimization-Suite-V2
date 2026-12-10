import * as THREE from 'three';

// Sample the final photograph on its original, single curved GLB cap. Only the
// measured overhangs are restored to their dry backgrounds. There is no second
// printed plate and therefore no parallax or doubled edges on either face.
function prepareCap(mesh,outlets,enable,sockets,underlay,underlayRect,profiles,source,mask){
  const material=mesh.material;
  material.onBeforeCompile=shader=>{
    shader.uniforms.uMovingHoney=enable;
    shader.uniforms.uOriginalTips={value:outlets.map(o=>new THREE.Vector4(o.rectUV[0]-.001,o.rootUV[1],o.rectUV[2]+.001,o.tipV))};
    shader.uniforms.uSockets={value:sockets};
    shader.uniforms.uLowerUnderlay={value:underlay};
    shader.uniforms.uUnderlayRect={value:underlayRect};
    shader.uniforms.uTipProfiles={value:profiles};
    shader.uniforms.uSource={value:source};
    shader.uniforms.uReplaced={value:mask};
    const helper=`
      uniform float uMovingHoney;uniform vec4 uOriginalTips[${outlets.length}],uUnderlayRect;
      uniform sampler2D uSockets,uLowerUnderlay,uTipProfiles,uSource,uReplaced;
      vec4 nativeCap(vec2 uv){
        vec4 artwork=mix(texture2D(uSource,uv),texture2D(map,uv),texture2D(uReplaced,uv).r);
        if(uMovingHoney<.5)return artwork;
        for(int i=0;i<${outlets.length};i++){
          vec4 box=uOriginalTips[i];
          if(uv.x<box.x||uv.x>box.z||uv.y<box.y||uv.y>box.w+.0019)continue;
          float q=clamp((uv.y-box.y)/(box.w-box.y),0.,1.)*${SAMPLES-1}.;
          float a=floor(q),tile=(float(i)+.5)/${outlets.length}.;
          vec2 r=mix(texture2D(uTipProfiles,vec2((a+.5)/${SAMPLES}.,tile)).rg,
            texture2D(uTipProfiles,vec2((min(${SAMPLES-1}.,a+1.)+.5)/${SAMPLES}.,tile)).rg,fract(q));
          float mask=1.-smoothstep(r.y+.00065,r.y+.00165,abs(uv.x-r.x));
          if(mask<=0.)continue;
          vec4 clean=texture2D(uSockets,uv);
          if(box.y>=uUnderlayRect.y){
            vec2 p=(uv-uUnderlayRect.xy)/uUnderlayRect.zw;
            if(all(greaterThanEqual(p,vec2(0.))) && all(lessThanEqual(p,vec2(1.)))){
              vec4 dry=texture2D(uLowerUnderlay,p);
              clean.rgb=mix(clean.rgb,dry.rgb,dry.a);
            }
          }
          return mix(artwork,clean,mask);
        }
        return artwork;
      }`;
    shader.fragmentShader=shader.fragmentShader.replace('void main() {',helper+'\nvoid main() {');
    shader.fragmentShader=shader.fragmentShader.replace('#include <map_fragment>','diffuseColor*=nativeCap(vMapUv);');
  };
  material.customProgramCacheKey=()=>'tac9-native-curve-moving-tip-'+outlets.length;
  material.needsUpdate=true;
}

// The original cap is curved and triangulated. Interpolate the real triangle
// carrying this UV instead of assuming an idealized sphere or using a nearby
// raised mesh. Front and rear instances have identical local coordinates.
function capContact(mesh,[u,v]){
  const geo=mesh.geometry,uv=geo.attributes.uv,p=geo.attributes.position,indices=geo.index;
  const n=indices?indices.count:uv.count;
  for(let f=0;f<n;f+=3){
    const a=indices?indices.getX(f):f,b=indices?indices.getX(f+1):f+1,c=indices?indices.getX(f+2):f+2;
    const x=uv.getX(a),y=uv.getY(a),abx=uv.getX(b)-x,aby=uv.getY(b)-y,acx=uv.getX(c)-x,acy=uv.getY(c)-y;
    const det=abx*acy-acx*aby;
    if(Math.abs(det)<1e-12)continue;
    const wb=((u-x)*acy-(v-y)*acx)/det,wc=(abx*(v-y)-aby*(u-x))/det,wa=1.-wb-wc;
    if(Math.min(wa,wb,wc)<-.000001)continue;
    const at=new THREE.Vector3().fromBufferAttribute(p,a).multiplyScalar(wa);
    const pt=new THREE.Vector3();
    at.addScaledVector(pt.fromBufferAttribute(p,b),wb).addScaledVector(pt.fromBufferAttribute(p,c),wc);
    const error=Math.hypot(x+abx*wb+acx*wc-u,y+aby*wb+acy*wc-v);
    return {at,error};
  }
  throw Error('Honey tip is outside the original curved globe UV at '+u+','+v);
}

const SAMPLES=96, SIDES=28, RINGS=28;
function splitDropGeometry(){
  // Separate rings meet at t=.5. They share exactly the same position until
  // the neck radius reaches zero, after which the lower lobe is free to fall.
  const uv=[],lobe=[],indices=[],vertices=[];
  for(let half=0;half<2;half++){
    const first=uv.length/2;
    for(let j=0;j<=RINGS;j++)for(let k=0;k<=SIDES;k++){
      uv.push(k/SIDES,(half+j/RINGS)*.5);lobe.push(half);vertices.push(0,0,0);
      if(j<RINGS&&k<SIDES){
        const a=first+j*(SIDES+1)+k,b=a+SIDES+1;
        indices.push(a,b,a+1,a+1,b,b+1);
      }
    }
  }
  const geo=new THREE.BufferGeometry();
  geo.setAttribute('position',new THREE.Float32BufferAttribute(vertices,3));
  geo.setAttribute('uv',new THREE.Float32BufferAttribute(uv,2));
  geo.setAttribute('aLobe',new THREE.Float32BufferAttribute(lobe,1));
  geo.setIndex(indices);
  return geo;
}

function measuredProfiles(outlets){
  const data=new Float32Array(outlets.length*SAMPLES*4);
  for(let i=0;i<outlets.length;i++){
    const o=outlets[i],rows=o.rowsUV;
    if(!rows.length || !(o.tipV>o.rootUV[1]))throw Error('Missing measured tip for '+o.glyph);
    let j=0;
    for(let k=0;k<SAMPLES;k++){
      const v=THREE.MathUtils.lerp(o.rootUV[1],o.tipV,k/(SAMPLES-1));
      while(j+1<rows.length-1 && rows[j+1][0]<v)j++;
      const a=rows[j],b=rows[Math.min(j+1,rows.length-1)],f=THREE.MathUtils.clamp((v-a[0])/Math.max(.000001,b[0]-a[0]),0,1);
      const left=THREE.MathUtils.lerp(a[1],b[1],f),right=THREE.MathUtils.lerp(a[2],b[2],f);
      data.set([(left+right)*.5,(right-left)*.5,v,1],(i*SAMPLES+k)*4);
    }
  }
  const strip=new THREE.DataTexture(data,SAMPLES,outlets.length,THREE.RGBAFormat,THREE.FloatType);
  strip.needsUpdate=true;return strip;
}

const tipVertex=`
  attribute vec3 aLip;attribute vec4 aCurvature,aRoot,aRun;attribute float aLobe;
  uniform sampler2D uMeasured;uniform float uSeconds;
  varying vec2 vTipUv;varying float vVisible;
  vec3 row(float t){
    float k=clamp(t,0.,1.)*${SAMPLES-1}.,a=floor(k);
    return mix(texture2D(uMeasured,vec2((a+.5)/${SAMPLES}.,aRoot.w)).rgb,
      texture2D(uMeasured,vec2((min(a+1.,${SAMPLES-1}.)+.5)/${SAMPLES}.,aRoot.w)).rgb,fract(k));
  }
  // Return [lateral offset, downward displacement, radius]. Source rows
  // describe the real, often asymmetric silhouette including the seated lip.
  vec3 volume(float t,float growth,float pinch){
    vec3 r=row(t);
    float neck=1.-pinch*exp(-pow((t-.5)/.147,2.));
    float terminal=1.-smoothstep(.973,1.,t);
    float radius=r.y*3.74*mix(1.,.07+(1.03+.12*aRun.w)*growth,smoothstep(.0,.35,t))*neck*terminal;
    // A reservoir at rest is just a shallow convex meniscus. Only a few
    // outlets feed at a time, so the lower line never becomes a row of pins.
    float sag=aRoot.z*t*mix(.036,1.45+.28*aRun.w,growth);
    return vec3((r.x-aRoot.x)*3.74*aCurvature.z*mix(.28,1.,growth),sag,max(0.,radius));
  }
  void main(){
    float t=uv.y,eventClock=fract(uSeconds/8.+aRun.y)*8.;
    float phase=clamp(eventClock/aRun.x,0.,1.);
    float growth=smoothstep(.035,.685,phase),pinch=smoothstep(.58,.755,phase);
    vec3 body=volume(t,growth,pinch);
    float sourceT=t,show=1.;
    if(phase>.755){
      float dt=max(0.,eventClock-.755*aRun.x);
      if(aLobe<.5){
        float recovery=smoothstep(.755,.985,phase);
        body=mix(volume(t,1.,1.),volume(t*2.,0.,0.),recovery);
        sourceT=mix(t,t*2.,recovery);
      }else{
        float q=(t-.5)*2.,sphere=clamp(2.*q-1.,-1.,1.);
        float release=smoothstep(0.,.23,dt);
        float fly=aRoot.z*(.16*dt+4.5*dt*dt);
        vec3 bulb=row(.83);
        float r=max(bulb.y*3.74,.004);
        float fade=1.-smoothstep(.72,1.,fly/aRun.z);
        show=fade*(1.-smoothstep(.96,1.,phase));
        vec3 sphereShape=vec3((bulb.x-aRoot.x)*3.74*aCurvature.z,
          aRoot.z*(1.45+.28*aRun.w)*.80+sphere*r*mix(1.20,.95,release)*show,
          sqrt(max(0.,1.-sphere*sphere))*r*show);
        body=mix(volume(t,1.,1.),sphereShape,release);
        body.y+=fly;
      }
    }
    float angle=uv.x*6.28318530718;
    vec2 dir=vec2(cos(angle),sin(angle));
    vec2 local=vec2(body.x+dir.x*body.z,-body.y);
    vec2 p=aCurvature.xy+local;
    float dome=sqrt(max(.02,4.-dot(p,p)))-aCurvature.w;
    float depth=aCurvature.z*(dome+.0055+body.z*(.30+.67*dir.y)*smoothstep(0.,.16,t));
    vec4 view=modelViewMatrix*vec4(aLip+vec3(local,depth),1.);
    vec3 sampleRow=row(sourceT);
    // Front side of a rear glyph mirrors in X in 3D but maps to identical art.
    vTipUv=vec2(sampleRow.x+aCurvature.z*dir.x*sampleRow.y*.945,sampleRow.z);
    vVisible=show;
    gl_Position=projectionMatrix*view;
  }`;
const tipFragment=`
  uniform sampler2D uArtwork,uSource,uReplaced;
  varying vec2 vTipUv;varying float vVisible;
  void main(){
    if(vVisible<.008)discard;
    gl_FragColor=vec4(mix(texture2D(uSource,vTipUv).rgb,texture2D(uArtwork,vTipUv).rgb,texture2D(uReplaced,vTipUv).r),1.);
  }`;

function movingTips(mesh,entries,count,uniforms,atlas){
  const geometry=splitDropGeometry();
  const attribute=(name,size,data)=>geometry.setAttribute(name,new THREE.InstancedBufferAttribute(new Float32Array(data),size));
  attribute('aLip',3,entries.flatMap(e=>e.at.toArray()));
  attribute('aCurvature',4,entries.flatMap(e=>{
    const x=e.at.x+mesh.position.x,y=e.at.y+mesh.position.y;
    return [x,y,e.side,Math.sqrt(Math.max(.02,4.-x*x-y*y))];
  }));
  attribute('aRoot',4,entries.flatMap(({outlet:o,id})=>[...o.rootUV,(o.tipV-o.rootUV[1])*3.74,(id+.5)/count]));
  attribute('aRun',4,entries.flatMap(({id,outlet:o})=>[1.95+.64*(.5+.5*Math.sin(id*3.1+.7)),
    (.078+id*.38196601125)%1,Math.min(.27,Math.max(.028,(o.clearanceUV??.080)*3.74)),Math.sin(id*2.39)]));
  const material=new THREE.ShaderMaterial({uniforms:{...uniforms,uMeasured:{value:atlas}},
    vertexShader:tipVertex,fragmentShader:tipFragment,side:THREE.DoubleSide});
  const drops=new THREE.InstancedMesh(geometry,material,entries.length);
  drops.frustumCulled=false;drops.name='Authored moving honey tips / '+mesh.name;mesh.add(drops);
  return {drops,dispose(){mesh.remove(drops);geometry.dispose();material.dispose();}};
}

export function createGlobeHoney({metadata,artwork,sockets,underlay,source,mask,caps}){
  const outlets=metadata.dripOutlets;
  if(!Array.isArray(outlets)||outlets.length<9)throw Error('Registered two-line honey tips are missing');
  const enable={value:1},seconds={value:0},uniforms={uSeconds:seconds,uArtwork:{value:artwork},uSource:{value:source},uReplaced:{value:mask}};
  if(caps.length!==2)throw Error('The two native curved logo caps are required');
  const atlas=measuredProfiles(outlets),registrations=[],runs=[];
  const rect=new THREE.Vector4(...(metadata.dripUnderlayRect??[811,2333,2474,978])).multiplyScalar(1/metadata.size);
  for(const mesh of caps){
    const entries=outlets.map((outlet,id)=>{
      const {at,error}=capContact(mesh,outlet.rootUV);
      const side=mesh.name.toLowerCase().includes('back')?-1:1;
      registrations.push({id,glyph:outlet.glyph,side,mesh:mesh.name,errorUV:error,local:at.toArray()});
      return {outlet,id,side:1,at};
    });
    prepareCap(mesh,outlets,enable,sockets,underlay,rect,atlas,source,mask);
    runs.push(movingTips(mesh,entries,outlets.length,uniforms,atlas));
  }
  return {enable,registrations,outlets,
    update(elapsed){
      seconds.value=THREE.MathUtils.euclideanModulo(elapsed,8);
      for(const {drops} of runs){
        drops.visible=enable.value>.5;
      }
    },
    dispose(){for(const run of runs)run.dispose();atlas.dispose();}};
}
