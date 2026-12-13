// Dry metal cut lines, in the original globe lettering's 200-unit design grid.
// SUITE uses the original U/I/T/E workshop outlines and .39 forward rake.
export function wordmarkForms(THREE,text) {
  const H=200, stem=62;
  const U=202,I=66,T=199,E=191;
  const cuts={
    U:[U,[[0,0],[stem,0],[stem,H-66],[71,H-57],[U-71,H-57],[U-stem,H-66],[U-stem,0],[U,0],[U,H-43],[U-32,H-4],[U-47,H],[32,H],[0,H-33]]],
    I:[I,[[11,0],[I,0],[I,H-15],[I-12,H],[0,H],[0,14]]],
    T:[T,[[17,0],[T,0],[T-10,44],[T-21,57],[T*.67,57],[T*.67,H-10],[T*.67-10,H],[T*.34,H],[T*.34,57],[0,57],[0,15]]],
    E:[E,[[19,0],[E,0],[E-10,40],[E-22,52],[stem,52],[stem,H*.36],[E-17,H*.36],[E-21,H*.57],[E-32,H*.62],[stem,H*.62],[stem,H-53],[E,H-53],[E-12,H-10],[E-25,H],[0,H],[0,20]]],
    S:[204,[[38,0],[204,0],[192,43],[178,54],[70,54],[58,61],[58,77],[154,77],[181,85],[181,157],[151,194],[137,200],[0,200],[9,158],[26,145],[119,145],[126,134],[126,122],[46,122],[11,110],[11,43]]],
    a:[164,[[30,47],[143,47],[160,64],[160,184],[149,200],[27,200],[0,182],[0,126],[22,105],[110,105],[110,95],[103,87],[19,87]],[[50,143],[50,160],[105,160],[110,153],[110,139],[56,139]]],
    C:[189,[[38,0],[169,0],[189,17],[189,50],[171,67],[124,67],[124,53],[69,53],[58,65],[58,131],[69,145],[124,145],[132,132],[187,132],[187,162],[150,200],[35,200],[0,165],[0,43]]],
    '9':[169,[[35,0],[139,0],[166,32],[166,157],[135,194],[119,200],[16,200],[16,157],[27,146],[99,146],[110,134],[110,122],[26,122],[0,99],[0,34]],[[55,55],[55,76],[60,82],[110,82],[110,57],[103,51],[61,51]]],
    '-':[85,[[10,103],[85,103],[84,122],[75,138],[0,138],[0,119]]],
    '_':[92,[[8,169],[92,169],[90,187],[79,200],[0,200],[0,183]]]
  };
  const shapes=[];let pen=0;
  for(const c of text){
    const [advance,outline,...holes]=cuts[c];const shape=new THREE.Shape();
    function trace(target,points){
      points.forEach(([x,y],i)=>target[i?'lineTo':'moveTo']((pen+x+.39*(H-y))/200,(H-y)/200));target.closePath();
    }
    trace(shape,outline);
    for(const points of holes){const hole=new THREE.Path();trace(hole,points);shape.holes.push(hole);}
    shapes.push(shape);pen+=advance+(text==='SUITE'?32:20);
  }
  return shapes;
}

export function registeredForms(THREE,plate){
  return plate.glyphs.map((g, index)=>{
    function draw(path,points){
      points.forEach(([x,y],i)=>path[i?'lineTo':'moveTo']((x+index*9)/225,(plate.height-y)/225));path.closePath();
      return path;
    }
    const shape=draw(new THREE.Shape(),g.outer);
    for(const hole of g.holes)shape.holes.push(draw(new THREE.Path(),hole));
    return shape;
  });
}
