import { addRoomWeather } from './room-weather.js';

// Isolate practical lights from the photographed room so each patch of bulbs breathes in place.
export async function placeChristmasRoom(){
  const response=await fetch('./christmas-gift-tree-4k.webp');
  if(!response.ok)throw new Error('Christmas room artwork is missing');
  const bytes=await response.arrayBuffer();
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),v=>v.toString(16).padStart(2,'0')).join('');
  const room=document.createElement('div');room.className='room-plate';document.body.prepend(room);
  const photo=new Image();photo.src=URL.createObjectURL(new Blob([bytes],{type:'image/webp'}));
  photo.alt='';await photo.decode();room.append(photo);
  const w=1920,h=Math.round(w*photo.naturalHeight/photo.naturalWidth);
  const source=document.createElement('canvas');source.width=w;source.height=h;
  const ctx=source.getContext('2d',{willReadFrequently:true});
  ctx.drawImage(photo,0,0,w,h);
  const rgb=ctx.getImageData(0,0,w,h).data,layers=[];
  const surround=document.createElement('canvas');surround.width=w;surround.height=h;
  const blur=surround.getContext('2d',{willReadFrequently:true});
  blur.filter='blur(4px)';blur.drawImage(source,0,0);
  const local=blur.getImageData(0,0,w,h).data;
  for(let i=0;i<4;i++){
    const glows=document.createElement('canvas');glows.width=w;glows.height=h;
    glows.className='warm-points';const layer=glows.getContext('2d'),buffer=layer.createImageData(w,h);
    layers.push({canvas:glows,layer,buffer});room.append(glows);
  }
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    const i=(y*w+x)*4,r=rgb[i],g=rgb[i+1],b=rgb[i+2];
    // Extract the warm point-source cores. Wide bright areas of velvet,
    // wood, and gold should not brighten and darken as a single surface.
    const amber=Math.max(0,Math.min(1,(r-b-11)/57));
    const luma=r*.38+g*.54+b*.08, nearby=local[i]*.38+local[i+1]*.54+local[i+2]*.08;
    const exposure=Math.max(0,Math.min(1,(luma-153)/77));
    const point=Math.max(0,Math.min(1,(luma-nearby-3)/39));
    const energy=amber*exposure*point;
    if(energy<.017)continue;
    const nx=x/w,ny=y/h;
    if(nx<.09 && ny>.36 && ny<.59)continue; // independently animated hearth
    const phase=Math.floor(nx*14.+ny*8.+1.7*Math.sin(ny*15.+nx*11.)+4)%4;
    const data=layers[phase].buffer.data;
    data[i]=255;data[i+1]=Math.min(248,g+20);data[i+2]=Math.min(204,b+19);data[i+3]=255*energy;
  }
  for(const g of layers){
    g.layer.putImageData(g.buffer,0,0);
    // Photograph-derived halation around the existing bulbs. This is
    // composed once, so only CSS opacity is animated during rendering.
    g.layer.save();g.layer.globalCompositeOperation='screen';g.layer.globalAlpha=.53;
    g.layer.filter='blur(3px)';g.layer.drawImage(g.canvas,0,0);g.layer.restore();
    delete g.buffer;
  }
  const moveWeather = addRoomWeather(room, photo);
  let zoom=1,offsetX=0,offsetY=0;
  return {hash,screenPoint:(u,v)=>[.5+(u-.5+offsetX)*zoom,.51+(v-.51+offsetY)*zoom],pose(cycle,release){
    const t=cycle*2*Math.PI;
    zoom=1.014+.005*Math.sin(t-.32)+.031*release;offsetX=.0011*Math.sin(t);offsetY=.001*Math.cos(t);
    room.style.transform='scale('+zoom+') translate('+(100*offsetX)+'%,'+(100*offsetY)+'%)';
    moveWeather(cycle);
    for(let i=0;i<layers.length;i++){
      const dimmer=.5+.32*Math.sin(t*(i%2+1)+i*1.83)+.18*Math.sin(t*(i%3+2)-i*2.37);
      layers[i].canvas.style.opacity=String(.10+.59*dimmer*dimmer);
    }
  }};
}
