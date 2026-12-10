import * as THREE from 'three';
import {lightHoney} from './cavity-surface.js';
import {PENDANT_FORMS} from './pendant-forms.js';

// The pressure / separation motion and cross sections are evaluated in Blender.
// Forward physical time drives the bead independently of the looping optical clock.
export function pendantMotion(index,elapsed) {
  const cell=PENDANT_FORMS.cells[index], cycle=PENDANT_FORMS.cycle;
  const phase=((elapsed/cell.period+cell.offset)%1+1)%1;
  const position=phase*(cycle.length-1), frame=Math.floor(position), fraction=position-frame;
  const first=cycle[frame],second=cycle[frame+1];
  const values=first.map((value,i)=>value+(second[i]-value)*fraction);
  const weights=values.slice(0,4).map(value=>Math.max(0,value));
  const sum=weights.reduce((a,b)=>a+b,0);
  return {weights:weights.map(w=>w/sum),body:cell.body,length:cell.length*values[4],
    bead:values[5],beadRadius:values[6]*cell.body,fall:values[7]*cell.length,beadStretch:values[8]*cell.length/cell.body};
}

// One continuous surface runs from the lip to the pendant tip. During suction its end
// moves onto the globe, then its tail follows when the corresponding reservoir is empty.
export function createViscousStreams({count,colors,sourcePools,referenceTexture,opticalTexture,reservoirTexture,group}) {
  const geometry=new THREE.CylinderGeometry(1,1,1,28,112,true);
  const starts=new Float32Array(count*3),movement=new Float32Array(count*4),opacity=new Float32Array(count),pressure=new Float32Array(count*4);
  const shape=[],rects=[],profileWidth=256,data=new Float32Array(profileWidth*count*4);
  sourcePools.forEach((s,i)=>{
    const [x,y,w,h]=s.rect,iw=referenceTexture.image.width,ih=referenceTexture.image.height;
    const cut=(s.neck[1]-y)/h;
    shape.push(colors[i],i*2.399963,cut,(i+.5)/count);
    rects.push(x/iw,1-(y+h)/ih,w/iw,h/ih);
    for(let k=0;k<profileWidth;k++) {
      const q=cut+(1-cut)*k/(profileWidth-1),span=s.spans[Math.min(h-1,Math.round(q*(h-1)))]||[w/2,w/2];
      data.set([(span[0]+span[1])/(2*w),(span[1]-span[0])/(2*s.bodyWidth),0,1],(i*profileWidth+k)*4);
    }
  });
  const profile=new THREE.DataTexture(data,profileWidth,count,THREE.RGBAFormat,THREE.FloatType);
  profile.needsUpdate=true;
  const widthSamples=PENDANT_FORMS.profiles[0].length;
  const forms=new THREE.DataTexture(new Float32Array(PENDANT_FORMS.profiles.flat()),widthSamples,5,THREE.RedFormat,THREE.FloatType);
  forms.needsUpdate=true;
  for(const [name,array,size] of [['aStart',starts,3],['aMovement',movement,4],['aOpacity',opacity,1],['aPressure',pressure,4],['aStyle',new Float32Array(shape),4],['aRect',new Float32Array(rects),4]]){
    geometry.setAttribute(name,new THREE.InstancedBufferAttribute(array,size));
  }
  const material=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,side:THREE.DoubleSide,
    uniforms:{uClock:{value:0},uProfile:{value:profile},uForms:{value:forms},uHoney:{value:referenceTexture},uOptics:{value:opticalTexture||referenceTexture},uPhotograph:{value:opticalTexture?1:0},uReservoir:{value:reservoirTexture||referenceTexture},uBakedLip:{value:reservoirTexture?1:0}},
    vertexShader:`uniform float uClock;uniform sampler2D uProfile,uForms;attribute vec3 aStart;
      attribute vec4 aMovement,aStyle,aRect,aPressure;attribute float aOpacity;
      varying vec3 vN;varying vec2 vUvHoney,vLocal;
      varying vec4 vLight;varying float vContact;
      vec3 spine(float t){
        float reach=aMovement.z,width=aMovement.y,hang=aMovement.x,seed=aStyle.y;
        vec2 direction=normalize(aStart.xy+vec2(.0001)),crossway=vec2(-direction.y,direction.x);
        vec3 start=aStart+vec3(0.,width*.032,-.006);
        vec3 rest=start+vec3(width*(.018*sin(uClock*.8+seed)), -hang,.018);
        vec3 target=vec3(direction*(.73+.08*sin(seed)),.24);
        vec3 end=mix(rest,target,reach);
        vec3 c1=start+vec3(width*.012*sin(seed),-hang*(.36+.89*reach),.014+.09*reach);
        vec3 c2=mix(rest+vec3(0.,hang*.34,0.),target+vec3(direction*.77+crossway*(sin(seed)*.61+.18),.32),reach);
        float s=1.-t;
        return s*s*s*start+3.*s*s*t*c1+3.*s*t*t*c2+t*t*t*end;
      }
      vec2 sampledProfile(float q){
        float f=clamp(q,0.,1.)*255.,i=floor(f);
        return mix(texture2D(uProfile,vec2((i+.5)/256.,aStyle.w)).rg,texture2D(uProfile,vec2((min(255.,i+1.)+.5)/256.,aStyle.w)).rg,fract(f));
      }
      float contour(float q){
        float row=clamp(q,0.,1.)*128., i=floor(row),j=min(128.,i+1.);
        float radius=0.;
        for(int pose=0;pose<5;pose++){
          float h=(float(pose)+.5)/5.;
          float weight=pose==4?aMovement.z:(1.-aMovement.z)*aPressure[min(pose,3)];
          radius+=weight*mix(texture2D(uForms,vec2((i+.5)/129.,h)).r,texture2D(uForms,vec2((j+.5)/129.,h)).r,fract(row));
        }
        return radius*(1.+(-.06+.18*(.5+.5*cos(aStyle.y)))*q);
      }
      void main(){
        float release=aMovement.w,reach=aMovement.z,u=uv.y;
        float t=mix(release,1.,u),around=uv.x*6.2831853;
        float width=aMovement.y,seed=aStyle.y;
        vec3 center=spine(t),tan=normalize(spine(min(1.,t+.001))-spine(max(0.,t-.001)));
        vec3 side=normalize(cross(tan,vec3(0.,0.,1.))),up=normalize(cross(side,tan));
        float travel=u*(3.+2.5*length(aStart.xy))-uClock*2.+seed;
        float neck=sin(u*3.14159);
        float feeding=.90+.10*sin(travel);
        float basal=contour(u);
        float bolus=pow(max(0.,.5+.5*cos(travel)),2.8)*.043*reach*neck;
        float radius=width*(basal+bolus)*mix(1.,feeding,neck*reach);
        // The draining tail pinches closed, then follows the rest of the strand into the globe.
        radius*=mix(1.,smoothstep(0.,.12,u),smoothstep(0.,.19,release));
        vec3 radial=side*cos(around)+up*sin(around);
        // A lens at the lip is nearly flat against the glass. Its front bulges
        // into a round pendant below the joint; this prevents a cut top ellipse.
        float contact=1.-smoothstep(.02,.21,t);
        vec3 outward=vec3(radial.xy,radial.z*(1.-.94*contact));
        vec3 pos=center+outward*radius;
        float delta=.008;
        float dRadius=(contour(min(1.,u+delta))-contour(max(0.,u-delta)))*width;
        float span=max(.001,length(spine(min(1.,t+delta))-spine(max(0.,t-delta))));
        vec3 n=normalize(radial-tan*clamp(dRadius/span,-6.,6.));
        float flowQ=clamp(u+.034*reach*sin(travel)*sin(u*3.14159),0.,1.);
        vec2 optic=sampledProfile(flowQ);
        float q=mix(aStyle.z,1.,flowQ);
        vUvHoney=aRect.xy+vec2(optic.x+cos(around)*optic.y*.95,1.-q)*aRect.zw;
        vLocal=vec2(cos(around),u*2.-1.);vN=n;
        float joint=smoothstep(0.,.034,u);
        vLight=vec4(aStyle.x,seed,aOpacity*mix(joint,1.,smoothstep(.02,.09,release)),reach);
        vContact=contact;
        gl_Position=projectionMatrix*modelViewMatrix*vec4(pos,1.);
      }`,
    fragmentShader:`uniform sampler2D uHoney,uOptics,uReservoir;uniform float uClock,uPhotograph,uBakedLip;
      varying vec3 vN;varying vec2 vUvHoney,vLocal;varying vec4 vLight;varying float vContact;
      ${lightHoney}
      void main(){
        if(vLight.z<.005)discard;
        vec3 n=normalize(vN);float facing=abs(n.z);
        vec3 tint=honeyLight(n,vLocal,vLight.x,vLight.y,.65+.22*facing,uClock,vec3(.02));
        vec3 photograph=texture2D(uHoney,vUvHoney).rgb;
        float s=vLight.y;
        vec2 warp=vec2(.48+.28*vLocal.x+.105*sin(vLocal.y*3.2+s),.51+.27*sin(vLocal.y*3.3+s-uClock*.7854));
        vec3 macro=texture2D(uOptics,vec2((warp.x+vLight.x)*.5,warp.y)).rgb;
        photograph=mix(photograph,macro,uPhotograph*.74);
        vec3 body=mix(tint,photograph,.46+.14*facing);
        vec3 reflection=reflect(vec3(0.,0.,-1.),n);
        float broad=pow(max(0.,dot(reflection,normalize(vec3(-.54,.48,.70)))),13.);
        float wet=pow(max(0.,dot(reflection,normalize(vec3(-.62,.35,.70)))),75.);
        float lower=pow(max(0.,dot(reflection,normalize(vec3(.50,-.71,.49)))),17.);
        vec3 glint=mix(vec3(1.,.78,.43),vec3(.46,.86,1.),vLight.x);
        body+=glint*(broad*.28+wet*.62+lower*.17);
        if(vContact>.001 && uBakedLip>.5){
          float index=floor(vLight.y/2.399963+.5);
          vec2 tile=vec2(mod(index,5.),3.-floor(index/5.));
          vec2 uv=vec2(clamp(.5-.5*vLocal.x,.002,.998),.007+.036*(1.-vContact));
          vec3 lip=texture2D(uReservoir,(tile+uv)/vec2(5.,4.)).rgb;
          lip*=1.25*mix(vec3(1.06,.97,.9),vec3(.93,.99,1.06),vLight.x);
          body=mix(body,lip,.97*vContact);
        }
        gl_FragColor=vec4(body,vLight.z);
      }`
  });
  const mesh=new THREE.InstancedMesh(geometry,material,count);
  mesh.name='rounded-source-honey';mesh.frustumCulled=false;mesh.renderOrder=4.1;
  group.add(mesh);
  const beads=new THREE.SphereGeometry(1,18,14);
  beads.setAttribute('aStyle',new THREE.InstancedBufferAttribute(new Float32Array(shape),4));
  const beadMaterial=new THREE.ShaderMaterial({
    uniforms:material.uniforms,
    vertexShader:`attribute vec4 aStyle;varying vec3 vN;varying vec2 vStyle;
      void main(){vN=normal;vStyle=aStyle.xy;gl_Position=projectionMatrix*modelViewMatrix*instanceMatrix*vec4(position,1.);}`,
    fragmentShader:`uniform float uClock;uniform sampler2D uOptics;varying vec3 vN;varying vec2 vStyle;
      ${lightHoney}
      void main(){vec3 n=normalize(vN);vec3 r=reflect(vec3(0.,0.,-1.),n);
        vec2 mapped=clamp(vec2(.48,.54)+n.xy*.29+vec2(.03*sin(vStyle.y),.04*cos(vStyle.y)),vec2(.04),vec2(.96));
        vec3 macros=texture2D(uOptics,vec2((mapped.x+vStyle.x)*.5,mapped.y)).rgb;
        vec3 tint=honeyLight(n,n.xy,vStyle.x,vStyle.y,.79,uClock,vec3(.016));
        vec3 glint=mix(vec3(1.,.82,.52),vec3(.48,.85,1.),vStyle.x);
        float key=pow(max(0.,dot(r,normalize(vec3(-.62,.35,.70)))),45.);
        gl_FragColor=vec4(mix(tint,macros,.50)+glint*key*.63,1.);}`
  });
  const pendants=new THREE.InstancedMesh(beads,beadMaterial,count),beadTransform=new THREE.Object3D();
  pendants.name='released-cavity-droplets';pendants.frustumCulled=false;pendants.renderOrder=4.1;
  group.add(pendants);
  function write(i,{start,hang,radius,reach,release,bead,beadRadius,beadStretch,fall,weights,amount}){
    starts.set(start.toArray(),i*3);movement.set([hang,radius,reach,release],i*4);opacity[i]=amount;
    pressure.set(weights,i*4);
    beadTransform.position.copy(start);beadTransform.position.y-=fall;
    const r=radius*beadRadius*bead;
    beadTransform.scale.set(r,r*beadStretch,r);
    beadTransform.updateMatrix();pendants.setMatrixAt(i,beadTransform.matrix);
  }
  function update(clock) {
    material.uniforms.uClock.value=clock;
    pendants.instanceMatrix.needsUpdate=true;
    for(const key of ['aStart','aMovement','aOpacity','aPressure'])geometry.attributes[key].needsUpdate=true;
  }
  return {write,update,dispose(){mesh.removeFromParent();pendants.removeFromParent();geometry.dispose();material.dispose();profile.dispose();forms.dispose();beads.dispose();beadMaterial.dispose();}};
}
