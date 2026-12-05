import * as THREE from 'three';

export const CHANNELS=[
  {a:[-65,315],b:[655,960],width:38,color:0,phase:.1},
  {a:[-65,535],b:[405,960],width:32,color:1,phase:1.4},
  {a:[1240,-55],b:[1735,350],width:34,color:1,phase:2.6},
  {a:[1140,970],b:[1730,610],width:36,color:0,phase:3.8}
];

export const CHANNEL_MASK_GLSL=`
  uniform vec2 uChannelA[${CHANNELS.length}],uChannelB[${CHANNELS.length}];
  uniform float uChannelWidths[${CHANNELS.length}];
  float troughBand(vec2 p,vec2 a,vec2 b,float width){
    vec2 direction=normalize(b-a),relative=p-a;
    float along=dot(relative,direction);
    if(along< -110.||along>length(b-a)+110.)return 0.;
    float across=abs(dot(relative,vec2(-direction.y,direction.x)));
    return 1.-smoothstep(width-4.,width,across);
  }
  float troughMask(vec2 p){
    float mask=0.;
    ${CHANNELS.map((_,i)=>`mask=max(mask,troughBand(p,uChannelA[${i}],uChannelB[${i}],uChannelWidths[${i}]));`).join('\n')}
    return mask;
  }
`;

const smooth=(a,b,x)=>THREE.MathUtils.smootherstep(x,a,b);

export function createChannelDrips({texture,background,screenPoint,group}){
  const sites=CHANNELS.flatMap(channel=>{
    const delta=new THREE.Vector2(channel.b[0]-channel.a[0],channel.b[1]-channel.a[1]);
    const length=delta.length(),direction=delta.normalize(),normal=new THREE.Vector2(-direction.y,direction.x);
    const side=normal.y>=0?1:-1;
    return [.14,.28,.43,.58,.73,.88].map(t=>({
      x:channel.a[0]+direction.x*length*t+normal.x*side*channel.width*.4,
      y:channel.a[1]+direction.y*length*t+normal.y*side*channel.width*.4,
      color:channel.color,phase:channel.phase
    }));
  });
  const count=sites.length*3,geometry=new THREE.PlaneGeometry(1,1,2,20);
  const colors=new Float32Array(count),amounts=new Float32Array(count),pools=new Float32Array(count);
  for(let i=0;i<sites.length;i++)pools[i]=1;
  for(const [name,array] of [['aColor',colors],['aAmount',amounts],['aPool',pools]])geometry.setAttribute(name,new THREE.InstancedBufferAttribute(array,1));
  const material=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,depthTest:true,side:THREE.DoubleSide,
    uniforms:{uAtlas:{value:texture},uDryMap:{value:background},uTime:{value:0},uAspect:{value:1},uChannelA:{value:CHANNELS.map(c=>new THREE.Vector2(...c.a))},uChannelB:{value:CHANNELS.map(c=>new THREE.Vector2(...c.b))},uChannelWidths:{value:CHANNELS.map(c=>c.width)}},
    vertexShader:`attribute float aColor,aAmount,aPool;uniform float uTime;varying vec2 vUv,vScreen;varying float vColor,vAmount,vPool;
      void main(){vec3 p=position;p.x+=sin(uTime*.7+uv.y*5.+aColor*3.)*.018*aPool*(1.-uv.y);vUv=uv;vColor=aColor;vAmount=aAmount;vPool=aPool;gl_Position=projectionMatrix*modelViewMatrix*instanceMatrix*vec4(p,1.);vScreen=gl_Position.xy/gl_Position.w*.5+.5;}`,
    fragmentShader:`uniform sampler2D uAtlas,uDryMap;uniform float uAspect;varying vec2 vUv,vScreen;varying float vColor,vAmount,vPool;
      ${CHANNEL_MASK_GLSL}
      void main(){
        float imageAspect=1672./941.;
        vec2 fit=uAspect>imageAspect?vec2(1.,imageAspect/uAspect):vec2(uAspect/imageAspect,1.);
        vec2 imageUv=(vScreen-.5)*fit+.5;
        vec2 pixel=vec2(imageUv.x,1.-imageUv.y)*vec2(1672.,941.);
        vec3 dry=texture2D(uDryMap,imageUv).rgb;
        float clip=troughMask(pixel)*(1.-smoothstep(.055,.12,max(dry.r,max(dry.g,dry.b))));
        if(clip<.001)discard;
        float row=vPool*.5;
        vec4 gold=texture2D(uAtlas,vec2((vUv.x*.96+.02+.04)*.5,row+(vUv.y*.96+.02)*.5));
        vec4 blue=texture2D(uAtlas,vec2(.5+(vUv.x*.96+.02-.032)*.5,row+(vUv.y*.96+.02)*.5));
        float ga=gold.a*(1.-vColor),ba=blue.a*vColor,alpha=ga+ba;
        if(alpha*vAmount*clip<.015)discard;
        gl_FragColor=vec4((gold.rgb*ga+blue.rgb*ba)/max(.001,alpha)*1.08,alpha*vAmount*clip);
      }`
  });
  const mesh=new THREE.InstancedMesh(geometry,material,count);
  mesh.name='channel-honey-drips';mesh.frustumCulled=false;mesh.renderOrder=3.5;mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);group.add(mesh);
  const dummy=new THREE.Object3D();
  function write(index,x,y,width,height,amount,color){
    const top=screenPoint(x/1672,y/941,-.065);
    const unit=screenPoint((x+width)/1672,y/941,-.065).distanceTo(top);
    const tall=screenPoint(x/1672,(y+height)/941,-.065).distanceTo(top);
    dummy.position.copy(top);dummy.position.y-=tall*.425;dummy.rotation.set(0,0,0);
    dummy.scale.set(unit,tall,1);if(amount<.001)dummy.scale.setScalar(.00001);
    dummy.updateMatrix();mesh.setMatrixAt(index,dummy.matrix);colors[index]=color;amounts[index]=amount;
  }
  function update(elapsed,gather){
    material.uniforms.uTime.value=elapsed;material.uniforms.uAspect.value=innerWidth/innerHeight;let visible=0;
    sites.forEach((site,index)=>{
      const color=site.color;
      const width=35+(index%3)*3,height=width*(2.3+.25*Math.sin(elapsed*.33+index));
      const amount=smooth(.15+index*.025,1.5+index*.025,elapsed)*(1-gather);
      write(index,site.x,site.y,width,height,amount,color);
      if(amount>.01)visible++;
      for(let lane=0;lane<2;lane++){
        const age=elapsed-(.55+lane*1.65+(index%6)*.12);
        const opacity=age>0&&age<2.3?smooth(0,.2,age)*(1-smooth(1.9,2.3,age))*(1-gather):0;
        const fall=Math.max(0,age)*10+Math.max(0,age)**2*18;
        write(sites.length*(lane+1)+index,site.x+Math.sin(index)*Math.max(0,age)*.8,site.y+height*.86+fall,13,23,opacity,color);
      }
    });
    mesh.instanceMatrix.needsUpdate=true;geometry.attributes.aColor.needsUpdate=true;geometry.attributes.aAmount.needsUpdate=true;
    return visible;
  }
  return {update,dispose(){mesh.removeFromParent();geometry.dispose();material.dispose();}};
}
