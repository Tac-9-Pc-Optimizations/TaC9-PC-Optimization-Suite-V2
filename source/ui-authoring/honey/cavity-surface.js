import * as THREE from 'three';

export function createWallProfiles(pools) {
  const rows=769,profiles=new Float32Array(rows*pools.length*4);
  pools.forEach((pool,index)=>{
    const [left,top,width,height]=pool.mappedRect;
    const cut=(pool.mappedNeck[1]-top)/height;
    for(let row=0;row<rows;row++) {
      const q=row/(rows-1),at=Math.min(1,q/cut)*(pool.openingRows.length-1);
      const lo=Math.floor(at),hi=Math.min(lo+1,pool.openingRows.length-1),mix=at-lo;
      const a=THREE.MathUtils.lerp(pool.openingRows[lo][0],pool.openingRows[hi][0],mix);
      const b=THREE.MathUtils.lerp(pool.openingRows[lo][1],pool.openingRows[hi][1],mix);
      const srcRow=Math.min(pool.spans.length-1,Math.round(q*(pool.spans.length-1)));
      const span=pool.spans[srcRow]||[pool.rect[2]/2,pool.rect[2]/2];
      profiles.set([(a-left)/width,(b-left)/width,span[0]/pool.rect[2],span[1]/pool.rect[2]],4*(index*rows+row));
    }
  });
  const texture=new THREE.DataTexture(profiles,rows,pools.length,THREE.RGBAFormat,THREE.FloatType);
  texture.needsUpdate=true;
  return texture;
}

// Colored absorption under the surface and two broad reflected studio lights.
// Shared by the reservoir and its stretched liquid so their exposure and color stay continuous.
export const lightHoney=`
vec3 honeyLight(vec3 n,vec2 local,float blue,float seed,float depth,float t,vec3 bed){
  vec3 r=reflect(vec3(0.,0.,-1.),normalize(n));
  float distortion=sin(local.y*3.2+seed+local.x*.5)*.11+sin(local.x*2.3-seed+t*.28)*.065;
  float path=r.x*.82+r.y*.57+distortion;
  float box=exp(-pow((path+.27)/.24,2.))*(.64+.36*sin(r.y*2.8+seed));
  float strip=exp(-pow((path+.55)/.052,2.))*(.53+.47*cos(r.y*2.4+seed*.7));
  float fill=exp(-pow((r.x*.36-r.y*.91+distortion-.62)/.23,2.));
  float curl=sin(local.x*2.5+sin(local.y*2.+seed)+seed)*.5+.5;
  vec3 dark=mix(vec3(.07,.006,.0004),vec3(.0009,.004,.046),blue);
  vec3 light=mix(vec3(1.03,.32,.005),vec3(.002,.14,.91),blue);
  float transmission=clamp(.05+depth*.13+(.5-.5*r.y)*.17+curl*.15,0.,1.);
  vec3 color=mix(dark,light,pow(transmission,1.63));
  color+=bed*mix(vec3(1.8,.88,.12),vec3(.15,.88,1.95),blue)*1.7;
  color+=light*(box*.69+fill*.58);
  vec3 reflected=mix(vec3(1.,.79,.44),vec3(.55,.8,1.),blue);
  return color+reflected*(strip*.64+box*.022+fill*fill*.12);
}`;
