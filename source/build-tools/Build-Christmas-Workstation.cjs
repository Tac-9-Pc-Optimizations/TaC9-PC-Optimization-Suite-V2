// Export the photographed workstation plus registered bulb and window mattes.
// node Build-Christmas-Workstation.cjs <source.png> <4x-detail.png> <authoring assets>
const sharp = require('sharp');
const path = require('node:path');

async function build(source, detail, destination) {
  const output = name => path.join(destination, 'christmas-window' + name + '.webp');
  const w = 1920, h = 1080;
  const raw = (file, width, height) => sharp(file).resize(width, height, {fit:'fill'}).removeAlpha().toColourspace('srgb').raw().toBuffer();
  const [photo, original4k, detail4k] = await Promise.all([raw(source,w,h),raw(source,3840,2160),raw(detail,3840,2160)]);
  // Use the extra detail for fine fan blades, needles and cables while retaining the photographic exposure.
  for (let i=0; i<original4k.length; i++) original4k[i] = Math.round(original4k[i]*.64 + detail4k[i]*.36);
  const faded = await sharp(photo,{raw:{width:w,height:h,channels:3}}).blur(4).raw().toBuffer();
  const lamps = Buffer.alloc(w*h*4);
  for (let y=0; y<h; y++) for (let x=0; x<w; x++) {
    const i=(y*w+x)*3, a=(y*w+x)*4;
    const [r,g,b]=[photo[i],photo[i+1],photo[i+2]];
    const px=x/w, py=y/h;
    const lights = px<.20 || (px>.23 && px<.66 && py>.58 && py<.70);
    const fans = px>.67 && px<.966 && py>.12 && py<.70;
    const peak=Math.max(r,g);
    const edge=peak-Math.max(faded[i],faded[i+1]);
    let strength=0;
    if(lights && r>g && g>b+12 && peak>160)
      strength=Math.min(1,Math.max(0,edge-3)/42)*Math.min(1,(peak-148)/75);
    if(fans && (r>g*1.5 || g>r*1.25) && peak>b*1.4 && peak>92)
      strength=Math.max(strength,Math.min(.78,Math.max(0,edge)/38)*Math.min(1,(peak-80)/85));
    lamps[a]=lamps[a+1]=lamps[a+2]=255; lamps[a+3]=Math.round(255*strength);
  }
  // Window glass in image coordinates. Cut the tower and monitor out so snow stays outdoors.
  const windowMask=Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1672 941" width="1920" height="1080">
    <defs><mask id="glass"><rect x="630" width="1042" height="590" fill="white"/>
      <path d="M307 235L1072 170 1077 510 312 535Z M1101 209L1418 74 1627 110 1637 707 1404 763 1097 666Z" fill="black"/>
      <path d="M622 0L622 595M734 0L734 593M970 0L970 597M1192 0L1192 591M1430 0L1430 598" fill="none" stroke="black" stroke-width="13"/>
      <path d="M626 149L1672 93M628 329L1672 303M630 496L1672 481" fill="none" stroke="black" stroke-width="10"/>
      <path d="M890 511V578M864 579H921" fill="none" stroke="black" stroke-width="18"/>
    </mask></defs><rect width="1672" height="941" fill="white" mask="url(#glass)"/></svg>`);
  await Promise.all([
    sharp(photo,{raw:{width:w,height:h,channels:3}}).webp({quality:92,smartSubsample:true}).toFile(output('')),
    sharp(original4k,{raw:{width:3840,height:2160,channels:3}}).webp({quality:92,smartSubsample:true}).toFile(output('-4k')),
    sharp(lamps,{raw:{width:w,height:h,channels:4}}).resize(1280,720).webp({quality:85,alphaQuality:95}).toFile(output('-lights')),
    sharp(windowMask).resize(1280,720).blur(.6).webp({quality:85,alphaQuality:96}).toFile(output('-glass'))
  ]);
}

build(...process.argv.slice(2)).catch(error=>{console.error(error);process.exitCode=1;});
