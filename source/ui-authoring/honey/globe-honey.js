import * as THREE from 'three';

export function createGlobeHoney(metadata,dropTexture){
  const {width,height,regions}=metadata,data=new Uint8Array(width*height);
  regions.forEach(region=>{
    const [ox,oy,w]=region.rect;
    region.spans.forEach((span,row)=>{
      if(!span)return;
      for(let x=span[0];x<=span[1];x++){
        const edge=THREE.MathUtils.smoothstep(Math.min(x-span[0]+.5,span[1]-x+.5),0,1.5);
        data[(oy+row)*width+ox+x]=Math.round(edge*255);
      }
    });
  });
  const mask=new THREE.DataTexture(data,width,height,THREE.RedFormat);
  mask.minFilter=mask.magFilter=THREE.LinearFilter;mask.needsUpdate=true;
  const time={value:0},charge={value:0},enable={value:1},materials=[];
  const count=regions.length;
  const declarations=`
    uniform sampler2D uGlobeHoneyMask,uGlobeHoneyDropMap;
    uniform float uGlobeHoneyTime,uGlobeHoneyCharge,uGlobeHoneyEnable;
    uniform vec2 uGlobeHoneySize;
    uniform vec4 uGlobeHoneyRegions[${count}];
    uniform float uGlobeHoneyColors[${count}];
    float wetHoney(vec3 c){
      float color=max(c.r-c.b,c.b-c.r);
      return smoothstep(.045,.16,color)*smoothstep(.06,.21,max(c.r,c.b));
    }
    vec4 animatedGlobeHoney(vec2 uv){
      vec2 pixel=uv*uGlobeHoneySize;
      vec4 base=texture2D(map,uv);
      float letters=step(300.,pixel.y)*(1.-step(1115.,pixel.y));
      float wet=wetHoney(base.rgb)*letters;
      float flow=pixel.y*.07+pixel.x*.045-uGlobeHoneyTime*(2.2+uGlobeHoneyCharge);
      vec2 slip=vec2(sin(flow*.73)*.7,cos(flow)*1.35)*wet/uGlobeHoneySize;
      vec4 moving=texture2D(map,uv+slip);
      float within=wetHoney(moving.rgb)*wet;
      base.rgb=mix(base.rgb,moving.rgb*(1.+.075*sin(flow)),within*.8*uGlobeHoneyEnable);
      if(uGlobeHoneyEnable<.5)return texture2D(map,uv);
      for(int i=0;i<${count};i++){
        vec4 region=uGlobeHoneyRegions[i];
        float x=region.x,y=region.y,w=region.z,h=region.w;
        float fluidAge=mod(uGlobeHoneyTime,5.2);
        float start=.18+float(i)*.073;
        float growth=smoothstep(start,start+1.6,fluidAge);
        float release=smoothstep(start+1.86,start+2.14,fluidAge);
        float lengthScale=mix(.72,1.38,growth)*(1.-release*.47826);
        float rootX=x+w*.5;
        if(abs(pixel.x-rootX)>w*.85||pixel.y<y-1.||pixel.y>y+h*2.9)continue;
        float oldMask=texture2D(uGlobeHoneyMask,uv).r;
        vec2 cleanUv=vec2((rootX+w*(pixel.x<rootX?-1.05:1.05))/uGlobeHoneySize.x,uv.y);
        base.rgb=mix(base.rgb,texture2D(map,cleanUv).rgb,oldMask);
        float q=(pixel.y-y)/max(1.,h*lengthScale);
        float pinch=exp(-pow((q-.35)/.2,2.))*smoothstep(start+1.55,start+1.86,fluidAge)*(1.-release);
        float widthScale=1.-pinch*.58;
        float sway=sin(uGlobeHoneyTime*1.25+float(i)*.8)*1.3*q*q;
        vec2 source=vec2(rootX+(pixel.x-rootX-sway)/widthScale,y+(pixel.y-y)/lengthScale);
        if(q>=0.&&q<=1.){
          vec2 sourceUv=source/uGlobeHoneySize;
          float alpha=texture2D(uGlobeHoneyMask,sourceUv).r;
          vec3 honey=texture2D(map,sourceUv).rgb;
          base.rgb=mix(base.rgb,honey*(1.+.04*sin(flow+float(i))),alpha);
        }
        float falling=fluidAge-start-1.86;
        if(falling>0.&&falling<1.4){
          float offset=falling*falling*55.;
          vec2 local=vec2((pixel.x-rootX)/(w*1.2)+.5,.5-(pixel.y-(y+h*1.38+offset))/(h*1.15));
          if(local.x>=0.&&local.x<=1.&&local.y>=0.&&local.y<=1.){
            float color=uGlobeHoneyColors[i];
            vec2 dropUv=vec2(color*.5+(local.x*.96+.02+mix(.032,-.04,color))*.5,(local.y*.96+.02)*.5);
            vec4 drop=texture2D(uGlobeHoneyDropMap,dropUv);
            float alpha=drop.a*smoothstep(0.,.06,falling)*(1.-smoothstep(.95,1.4,falling));
            base.rgb=mix(base.rgb,drop.rgb,alpha);
          }
        }
      }
      return base;
    }
  `;
  function apply(material){
    material.onBeforeCompile=shader=>{
      Object.assign(shader.uniforms,{
        uGlobeHoneyMask:{value:mask},uGlobeHoneyTime:time,uGlobeHoneyCharge:charge,uGlobeHoneyEnable:enable,
        uGlobeHoneyDropMap:{value:dropTexture},uGlobeHoneyColors:{value:regions.map(r=>r.color)},
        uGlobeHoneySize:{value:new THREE.Vector2(width,height)},
        uGlobeHoneyRegions:{value:regions.map(r=>new THREE.Vector4(...r.rect))}
      });
      shader.fragmentShader=shader.fragmentShader.replace('void main() {',declarations+'\nvoid main() {');
      shader.fragmentShader=shader.fragmentShader.replace('#include <map_fragment>',`
        #ifdef USE_MAP
          diffuseColor*=animatedGlobeHoney(vMapUv);
        #endif
      `);
    };
    material.customProgramCacheKey=()=>`tac9-letter-attached-honey-v2-${count}`;
    material.userData.honeyAnimation='letter-attached-surface-drips';
    materials.push(material);return material;
  }
  return {apply,regions,enable,mask,materials,update(elapsed,gather){time.value=elapsed;charge.value=gather;},dispose(){mask.dispose();}};
}
