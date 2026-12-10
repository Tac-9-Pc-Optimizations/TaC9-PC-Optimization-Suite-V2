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

export function createChannelDrips({opticalTexture,screenPoint,group}){
  // Unequal spacing follows the low spots on each pictured rail.
  const outlets=[[.18,.315,.73],[.37,.78],[.21,.69],[.31,.55,.82]];
  const sites=CHANNELS.flatMap((channel,i)=>{
    const a=new THREE.Vector2(...channel.a), b=new THREE.Vector2(...channel.b);
    const d=b.clone().sub(a).normalize();
    const down=new THREE.Vector2(-d.y,d.x).multiplyScalar(Math.sign(d.x));
    return outlets[i].map(fraction=>{
      const p=a.clone().lerp(b,fraction).addScaledVector(down,channel.width*.21);
      return {x:p.x,y:p.y,color:channel.color};
    });
  });
  const geometry=new THREE.PlaneGeometry(1,1);
  const styles=new Float32Array(sites.length*3);
  geometry.setAttribute('aStyle',new THREE.InstancedBufferAttribute(styles,3));
  const material=new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,
    uniforms:{uMap:{value:opticalTexture},uTime:{value:0}},
    vertexShader:`attribute vec3 aStyle;varying vec3 vStyle;varying vec2 vUv;
      void main(){vStyle=aStyle;vUv=uv;gl_Position=projectionMatrix*modelViewMatrix*instanceMatrix*vec4(position,1.);}`,
    fragmentShader:`uniform sampler2D uMap;uniform float uTime;varying vec3 vStyle;varying vec2 vUv;
      void main(){
        float q=1.-vUv.y,seed=vStyle.z;
        float axis=.5+.055*sin(seed+q*3.)*q;
        float neck=.075+.37*exp(-q*6.);
        float nose=.22*sqrt(max(0.,1.-pow((q-.76)/.24,2.)));
        float span=max(neck*(1.-smoothstep(.74,1.,q)),nose);
        float x=(vUv.x-axis)/max(span,.001);
        float alpha=(1.-smoothstep(.93,1.,abs(x)))*vStyle.y;
        if(alpha<.005)discard;
        float clock=uTime*.785398;
        float u=clamp(.5+x*.35+.05*sin(seed+q*4.),.01,.99);
        float v=q*.44+seed*.24+.025*sin(clock+seed);
        vec3 syrup=texture2D(uMap,vec2((u+vStyle.x)*.5,v)).rgb;
        float edge=exp(-pow((x+.76+.1*sin(q*7.+seed))/.105,2.));
        vec3 glint=mix(vec3(.9,.6,.21),vec3(.32,.6,1.),vStyle.x);
        gl_FragColor=vec4(syrup*(.84+.16*q)+glint*edge*.32,alpha);
      }`
  });
  const mesh=new THREE.InstancedMesh(geometry,material,sites.length);
  mesh.name='channel-honey-drips';mesh.frustumCulled=false;mesh.renderOrder=3.5;
  mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);group.add(mesh);
  const transform=new THREE.Object3D();
  function update(elapsed,gather){
    material.uniforms.uTime.value=elapsed;
    let visible=0;
    sites.forEach((site,i)=>{
      const seed=i*2.39996;
      const bulge=(1+Math.sin(elapsed*.785398+seed))*.5;
      const width=11+5*(1+Math.cos(seed));
      const height=width*(1.05+.68*bulge+.64*(1+Math.sin(seed)));
      const top=screenPoint(site.x/1672,site.y/941,-.065);
      const w=screenPoint((site.x+width)/1672,site.y/941,-.065).distanceTo(top);
      const h=screenPoint(site.x/1672,(site.y+height)/941,-.065).distanceTo(top);
      transform.position.copy(top);transform.position.y-=h*.5;
      transform.scale.set(w,h,1);transform.updateMatrix();mesh.setMatrixAt(i,transform.matrix);
      const amount=smooth(.2+.07*i,1.3+.09*i,elapsed)*(1-gather);
      styles.set([site.color,amount,seed],3*i);
      if(amount>.01)visible++;
    });
    mesh.instanceMatrix.needsUpdate=true;geometry.attributes.aStyle.needsUpdate=true;
    return visible;
  }
  return {update,dispose(){mesh.removeFromParent();geometry.dispose();material.dispose();}};
}
