// Embedded flakes are in globe coordinates. Each lane repeats on an eight-second boundary.
export const snowInlay = `
  const float TAU = 6.283185307;
  float snowHash(vec2 p) {
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
  }
  float layerOfIce(vec2 point,float longitude,float depth,float clock,float nearLayer) {
    float columns=mix(39.,27.,nearLayer);
    float rows=mix(5.,3.5,nearLayer);
    float repeats=mix(3.,4.,nearLayer);
    vec2 grid=vec2(longitude*columns,point.y*rows+clock*repeats);
    vec2 cell=vec2(mod(floor(grid.x),columns),mod(floor(grid.y),repeats));
    cell.y+=47.*nearLayer;
    float seed=snowHash(cell);
    if(seed<.25)return 0.;
    float variation=snowHash(cell+vec2(5.7,21.6));
    float wind=sin(TAU*(clock+seed))+.38*sin(TAU*(clock*2.+variation));
    vec2 center=vec2(.26+.49*seed+.085*wind,.25+.5*variation);
    vec2 local=fract(grid)-center;
    local*=vec2(TAU*max(.27,depth)/columns,1./rows);
    float radius=mix(.006,.0115,nearLayer)*(.68+.8*variation);
    radius*=mix(.59,1.,smoothstep(.04,.82,depth));
    float distance=length(local);
    float aa=max(.0006,fwidth(point.y)*.76);
    float disc=1.-smoothstep(radius*.63-aa,radius*.76+aa,distance);
    float result=disc*.74;
    if(nearLayer>.5&&variation>.24){
      float tilt=TAU*(variation+.08*sin(TAU*(clock+seed)));
      float ray=abs(mod(atan(local.y,local.x)-tilt+TAU/12.,TAU/6.)-TAU/12.);
      float spine=distance*sin(ray);
      float stem=1.-smoothstep(radius*.09,radius*.09+aa,spine);
      float branch=1.-smoothstep(radius*.075,radius*.075+aa,abs(spine-(distance-radius*.48)*.65));
      branch*=smoothstep(radius*.43,radius*.61,distance)*(1.-smoothstep(radius*.78,radius*.89,distance));
      float tips=1.-smoothstep(radius-aa,radius+aa,distance);
      result=max(disc*.40,max(stem,branch)*tips);
    }
    return result*mix(.54,.94,nearLayer)*(.78+.22*cos(TAU*(clock+variation)));
  }
  vec3 fallingIce(vec3 light,vec2 point,float yaw,float clock,float visibility) {
    if(visibility<.0001)return light;
    float z=sqrt(max(0.,1.-dot(point,point)));
    float longitude=atan(point.x,z)/TAU-yaw;
    float distant=layerOfIce(point,longitude+.015*z,z,clock,0.);
    float near=layerOfIce(point,longitude-.025*z,z,clock,1.);
    float silver=near+distant*(1.-near);
    float brightness=dot(light,vec3(.2126,.7152,.0722));
    float reflection=1.-.5*smoothstep(.2,.77,brightness);
    vec3 ice=mix(vec3(.52,.76,.81),vec3(.96,1.,1.),near);
    return mix(light,ice,silver*reflection*visibility*smoothstep(.01,.36,z));
  }
`;
