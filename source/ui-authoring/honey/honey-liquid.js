import * as THREE from 'three';
import {createWallProfiles,lightHoney} from './cavity-surface.js';
import {createViscousStreams,pendantMotion} from './viscous-streams.js';

const smooth=(a,b,x)=>THREE.MathUtils.smootherstep(x,a,b);

export function createHoneyLiquid({referenceTexture,backgroundTexture,opticalTexture,reservoirTexture,sourcePools,anchors,screenPoint,group}) {
  const count=sourcePools.length,geometry=new THREE.PlaneGeometry(1,1,12,256);
  const referenceRects=[],wallRects=[],appearance=[],motion=new Float32Array(count*4);
  sourcePools.forEach((s,i)=>{
    const [x,y,w,h]=s.rect,[mx,my,mw,mh]=s.mappedRect;
    referenceRects.push(x/referenceTexture.image.width,1-(y+h)/referenceTexture.image.height,w/referenceTexture.image.width,h/referenceTexture.image.height);
    wallRects.push(mx/1672,my/941,mw/1672,mh/941);
    appearance.push(s.color,(i+.5)/count,(s.neck[1]-y)/h,i*2.399963);
  });
  const profiles=createWallProfiles(sourcePools);
  for(const [name,data] of [['aReference',referenceRects],['aWall',wallRects],['aStyle',appearance],['aMotion',motion]]) {
    geometry.setAttribute(name,new THREE.InstancedBufferAttribute(data instanceof Float32Array?data:new Float32Array(data),4));
  }
  const material=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,side:THREE.DoubleSide,
    uniforms:{uProfiles:{value:profiles},uReference:{value:referenceTexture},uOptics:{value:opticalTexture||referenceTexture},uPhotograph:{value:opticalTexture?1:0},uReservoir:{value:reservoirTexture||referenceTexture},uBake:{value:reservoirTexture?1:0},uDry:{value:backgroundTexture},uTime:{value:0}},
    vertexShader:`attribute vec4 aReference,aWall,aStyle,aMotion;
      uniform sampler2D uProfiles;
      varying vec4 vLiquid,vStyle,vRect;varying vec2 vLocal,vReference,vDry,vSurface;varying float vWaterline;
      vec4 profile(float q){
        float row=clamp(q,0.,1.)*768.,ix=floor(row);
        return mix(texture2D(uProfiles,vec2((ix+.5)/769.,aStyle.y)),texture2D(uProfiles,vec2((min(768.,ix+1.)+.5)/769.,aStyle.y)),fract(row));
      }
      void main(){
        float row=(1.-uv.y)*aStyle.z;
        float retreat=mix(aMotion.w,1.,1.-pow(1.-aMotion.y,.86));
        float outRow=mix(row,aStyle.z,retreat);
        float funnel=pow(sin(3.14159*uv.x),.7)*(.23+.06*sin(aStyle.w+uv.x*3.));
        outRow+=(aStyle.z-outRow)*4.*retreat*(1.-retreat)*funnel;
        vec4 from=profile(row),to=profile(outRow);
        float x=mix(to.x,to.y,uv.x);
        vReference=aReference.xy+vec2(mix(from.z,from.w,uv.x),1.-row)*aReference.zw;
        vDry=vec2(aWall.x+x*aWall.z,1.-aWall.y-outRow*aWall.w);
        vLocal=vec2(x*2.-1.,outRow/aStyle.z*2.-1.);
        vSurface=vec2(uv.x*2.-1.,row/aStyle.z);
        float topDistance=row/aStyle.z*(1.-retreat);
        float sideDistance=min(uv.x,1.-uv.x)*(to.y-to.x);
        vLiquid=vec4(sideDistance,topDistance,aMotion.x,aMotion.y);
        vStyle=aStyle;vRect=aReference;vWaterline=retreat;
        gl_Position=projectionMatrix*modelViewMatrix*instanceMatrix*vec4(x-.5,.5-outRow,0.,1.);
      }`,
    fragmentShader:`uniform sampler2D uReference,uDry,uOptics,uReservoir;uniform float uTime,uPhotograph,uBake;
      varying vec4 vLiquid,vStyle,vRect;varying vec2 vLocal,vReference,vDry,vSurface;varying float vWaterline;
      ${lightHoney}
      void main(){
        if(vLiquid.z<.005||vLiquid.w>.9995)discard;
        float seed=vStyle.w,blue=vStyle.x,t=uTime,drain=vLiquid.w;
        // Contact angle rises against the real inner wall. The top rolls downward as the reservoir pours out.
        float seam=min(vLiquid.x,vLiquid.y*.91);
        // MSAA covers the photographic boundary. Insetting a second alpha ramp here
        // exposed a dark line between the liquid and the actual metal edge.
        float coverage=vLiquid.z;
        float edge=exp(-seam*28.);
        vec2 edgeDir=vec2(dFdx(seam),dFdy(seam));edgeDir/=max(length(edgeDir),.0002);
        vec2 p=vLocal;
        float wave=sin(p.y*3.6+seed+t*.49+sin(p.x*1.9-seed)*.8);
        vec2 slope=vec2(.26*p.x+.105*sin(p.y*3.+seed)+.085*wave,.28*p.y-.08+ .08*cos(p.x*2.6-seed+t*.39));
        slope+=edgeDir*edge*.74;
        float beadAt=.84+.085*sin(seed);
        slope.x+=vSurface.x*.21*smoothstep(beadAt,1.,vSurface.y);
        slope.y+=drain*(.2+.12*sin(seed+p.x*3.));
        vec3 n=normalize(vec3(slope,1.));
        vec3 substrate=texture2D(uDry,vDry+slope*vec2(.004,.006)).rgb;
        vec3 color=honeyLight(n,p,blue,seed,1.-edge,t,substrate);
        // Fold and refract a crop of the photographed liquid beneath a smooth curved surface.
        // Seed-dependent orientation, scale and phase avoid stamping the same reflection in each cell.
        float theta=seed+sin(seed*2.3)*.7;
        mat2 rotation=mat2(cos(theta),sin(theta),-sin(theta),cos(theta));
        vec2 optic=rotation*(p*vec2(.25,.18)+slope*.13);
        optic+=.069*vec2(sin(optic.y*9.+seed+t*.7854),sin(optic.x*6.-seed+t*.7854));
        vec2 detailUv=clamp(vec2(.5+sin(seed*2.7)*.07,.652+cos(seed*2.2)*.04)+optic,vec2(.08,.44),vec2(.92,.86));
        vec3 refracted=texture2D(uReference,vRect.xy+detailUv*vRect.zw).rgb;
        vec2 macro=clamp(vec2(.51+sin(seed+1.)*.135,.51+cos(seed)*.135)+optic*.88,vec2(.045),vec2(.955));
        vec3 photographic=texture2D(uOptics,vec2((macro.x+blue)*.5,macro.y)).rgb;
        refracted=mix(refracted,photographic,uPhotograph);
        color=mix(color,refracted*mix(vec3(.93,.78,.53),vec3(.48,.74,1.),blue),.52*(1.-edge*.65));
        // Narrow wet lacquer at the lip retains the original high-resolution optical grain.
        vec3 sampled=texture2D(uReference,vReference).rgb;
        color+=sampled*(edge*.49+.014);
        if(uBake>.5){
          // Each tile is an independent Cycles render of this opening and its inclusions.
          // Preserve the baked optical depth while the moving surface advects its reflections.
          float index=floor(vStyle.y*19.);
          vec2 tile=vec2(mod(index,5.),3.-floor(index/5.));
          vec2 photo=vec2(.5+.5*vSurface.x,1.-vSurface.y);
          vec2 wavelet=vec2(sin(seed+photo.y*5.+t*.785398),cos(seed*.73+photo.x*4.2+t*.785398));
          photo+=wavelet*(.006+.012*drain)*sin(3.14159*photo.x)*sin(3.14159*photo.y);
          vec3 baked=texture2D(uReservoir,(tile+clamp(photo,.002,.998))/vec2(5.,4.)).rgb;
          vec3 transmitted=baked*(1.25+.05*wave)*mix(vec3(1.06,.97,.90),vec3(.93,.99,1.06),blue);
          color=mix(transmitted,color,.055+.06*drain);
        }
        float bank=smoothstep(.015,.12,vWaterline);
        float rounding=exp(-pow((vLiquid.y-.012)/.015,2.));
        float sheen=exp(-pow((vLiquid.y-.010)/.005,2.));
        color*=1.-bank*.23*rounding;
        color+=bank*(.40+.31*sin(vSurface.x*3.+seed))*(sheen+.11*rounding)*mix(vec3(1.,.6,.14),vec3(.23,.57,1.),blue);
        // Air inclusions beneath the surface bend the reflected light around a thin crescent.
        if(uBake<.5)for(int i=0;i<4;i++){
          float j=float(i),id=seed+j*3.19;
          vec2 center=vec2(sin(id*3.7)*.68,cos(id*2.15)*.61);
          float r=.011+.019*fract(sin(id*9.33+1.4)*735.16);
          vec2 d=(p-center)/r;float l=length(d),ring=1.-smoothstep(.72,1.24,l);
          float rim=smoothstep(.65,.91,l)*ring;
          color*=1.-ring*.19;
          color+=mix(vec3(1.,.72,.28),vec3(.48,.8,1.),blue)*rim*clamp(-d.x+d.y,0.,1.)*.63;
        }
        gl_FragColor=vec4(color,coverage);
      }`
  });
  const mesh=new THREE.InstancedMesh(geometry,material,count);
  mesh.name='wall-fitted-liquid';mesh.frustumCulled=false;mesh.renderOrder=4;
  mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);group.add(mesh);
  const streams=createViscousStreams({count,colors:anchors.map(a=>a[2]),sourcePools,referenceTexture,opticalTexture,reservoirTexture,group});
  const transform=new THREE.Object3D();
  function update(age,gather,elapsed=age,surfaceTime=elapsed) {
    material.uniforms.uTime.value=surfaceTime;
    let remaining=0,flowCount=0;
    sourcePools.forEach((source,index)=>{
      const [x,y,w,h]=source.mappedRect,[lx,ly]=source.mappedNeck;
      const delay=(index%4)*.035,emergence=smooth(delay,delay+.72,age);
      const reach=smooth(4.4+(index%5)*.13,6.42+(index%5)*.12,age);
      const drain=smooth(4.43+(index%5)*.11,7.7+(index%4)*.09,age);
      const release=smooth(7.71+(index%4)*.09,8.48,age);
      const cut=appearance[index*4+2],fill=emergence*(1-drain);
      remaining+=fill;
      if(reach>.002&&release<.999)flowCount++;
      const start=screenPoint(lx/1672,ly/941,-.074),corner=screenPoint(x/1672,y/941,-.08);
      const width=screenPoint((x+w)/1672,y/941,-.08).distanceTo(corner),height=screenPoint(x/1672,(y+h)/941,-.08).distanceTo(corner);
      transform.position.copy(screenPoint((x+w*.5)/1672,(y+h*.5)/941,-.08));
      transform.scale.set(width,height,1);transform.updateMatrix();mesh.setMatrixAt(index,transform.matrix);
      motion.set([emergence,drain,reach,0],index*4);
      const {length,weights,bead:beadScale,beadRadius,beadStretch,fall}=pendantMotion(index,elapsed);
      const hang=width*THREE.MathUtils.lerp(length,.81,reach)*emergence;
      const bead=beadScale*(1-reach)*emergence;
      streams.write(index,{start,hang,radius:width,reach,release,bead,beadRadius,beadStretch,
        weights,fall:width*fall,amount:emergence*(1-smooth(.94,1.,release))});
    });
    mesh.instanceMatrix.needsUpdate=true;geometry.attributes.aMotion.needsUpdate=true;streams.update(surfaceTime);
    return {remaining,flowCount};
  }
  return {update,dispose(){geometry.dispose();material.dispose();mesh.removeFromParent();profiles.dispose();streams.dispose();}};
}
