import * as THREE from 'three';

export function createSourceMasks(sources){
  const tileWidth=256,tileHeight=384,columns=6,rows=Math.ceil(sources.length/columns);
  const width=tileWidth*columns,height=tileHeight*rows,data=new Uint8Array(width*height);
  sources.forEach((source,index)=>{
    const ox=(index%columns)*tileWidth,oy=Math.floor(index/columns)*tileHeight;
    for(let y=0;y<tileHeight;y++){
      const span=source.spans[Math.min(source.rect[3]-1,Math.floor(y*source.rect[3]/tileHeight))];
      if(!span)continue;
      const left=span[0]/source.rect[2]*tileWidth,right=span[1]/source.rect[2]*tileWidth;
      for(let x=Math.max(0,Math.ceil(left-1));x<Math.min(tileWidth,right+2);x++){
        const alpha=THREE.MathUtils.smoothstep(Math.min(x-left+1,right-x+1),0,1.5);
        const py=oy+tileHeight-1-y;
        data[py*width+ox+x]=Math.round(alpha*255);
      }
    }
  });
  const texture=new THREE.DataTexture(data,width,height,THREE.RedFormat);
  texture.minFilter=texture.magFilter=THREE.LinearFilter;texture.needsUpdate=true;
  return {texture,rects:sources.map((s,i)=>[(i%columns)*tileWidth/width,Math.floor(i/columns)*tileHeight/height,tileWidth/width,tileHeight/height])};
}
