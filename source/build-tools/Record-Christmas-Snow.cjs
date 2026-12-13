const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const {once}=require('node:events');

// Freeze all movement except the particles baked inside the transparent emerald band.
module.exports=async function recordSnow(page,sharp,ffmpeg,directory){
  await page.setViewportSize({width:1600,height:1420});
  await page.evaluate(()=>{document.body.style.background='#000';});
  const session=await page.context().newCDPSession(page);
  const clip={x:280,y:504,width:1040,height:548,scale:1};
  const capture=async(t,layer=0)=>{
    await page.evaluate(([s,l])=>window.inspectChristmasSnow(s,l),[t,layer]);
    const result=await session.send('Page.captureScreenshot',{format:'png',fromSurface:true,optimizeForSpeed:true,clip});
    return Buffer.from(result.data,'base64');
  };
  const raw=image=>sharp(image).removeAlpha().raw().toBuffer();
  const bare=await raw(await capture(0,1)),mask=await raw(await capture(0,2));
  const first=await capture(0),later=await capture(1.5);
  const firstPixels=await raw(first),laterPixels=await raw(later);
  let moving=0,occlusionViolations=0,snowTouched=0;
  for(let i=0;i<bare.length;i+=3){
    const change=(a,b)=>Math.max(Math.abs(a[i]-b[i]),Math.abs(a[i+1]-b[i+1]),Math.abs(a[i+2]-b[i+2]));
    if(change(firstPixels,laterPixels)>=8)moving++;
    if(change(firstPixels,bare)>=4 || change(laterPixels,bare)>=4){
      snowTouched++;
      if(mask[i]===0)occlusionViolations++;
    }
  }
  assert.ok(moving>350,'The snow did not visibly move in the stationary globe');
  assert.equal(occlusionViolations,0,'Snow leaked onto a letter or outside the emerald material');
  await Promise.all([[first,'snow-at-0s.jpg'],[later,'snow-at-1.5s.jpg']].map(([image,name])=>sharp(image).jpeg({quality:96,chromaSubsampling:'4:4:4'}).toFile(path.join(directory,name))));
  const video=path.join(directory,'Snow-behind-the-lettering.mp4');
  const encoder=spawn(ffmpeg,['-y','-hide_banner','-loglevel','error','-f','image2pipe','-framerate','30','-i','pipe:0','-an','-c:v','libx264','-crf','16','-pix_fmt','yuv420p','-movflags','+faststart',video],{windowsHide:true,stdio:['pipe','ignore','inherit']});
  const done=once(encoder,'close');
  try {
    for(let i=0;i<90;i++){
      const image=i===0?first:await capture(i/30);
      if(!encoder.stdin.write(image))await once(encoder.stdin,'drain');
    }
    encoder.stdin.end();
    assert.equal((await done)[0],0,'Snow study video export failed');
  } finally {
    if(encoder.exitCode===null)encoder.kill();
  }
  const proof={yawDegrees:0,clip,seconds:3,frames:90,movingPixels:moving,snowTouchedPixels:snowTouched,occlusionViolations,video};
  fs.writeFileSync(path.join(directory,'snow-occlusion.json'),JSON.stringify(proof,null,2));
  console.log(JSON.stringify(proof));
};
