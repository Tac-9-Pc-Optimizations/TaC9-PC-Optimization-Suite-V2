const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {spawn}=require('node:child_process'),{once}=require('node:events');

// Use identical geometry and depth testing; saturated magenta identifies only the coupon fragments.
module.exports=async function verify(page,sharp,out,ffmpeg,choice){
  const width=1280,height=720,capture=await page.context().newCDPSession(page);
  await page.setViewportSize({width,height});
  async function coverage(time,hideWall){
    await page.evaluate(([t,hidden])=>window.inspectCouponCoverage(t,hidden),[time,hideWall]);
    const snap=await capture.send('Page.captureScreenshot',{format:'png',fromSurface:true,optimizeForSpeed:true,clip:{x:0,y:0,width,height,scale:1}});
    const pixels=await sharp(Buffer.from(snap.data,'base64')).removeAlpha().raw().toBuffer();
    let area=0,left=width,right=-1,top=height,bottom=-1;
    for(let i=0;i<pixels.length;i+=3){
      if(pixels[i]>238&&pixels[i+1]<15&&pixels[i+2]>238){
        const x=(i/3)%width,y=Math.floor((i/3)/width);
        area++;left=Math.min(left,x);right=Math.max(right,x);top=Math.min(top,y);bottom=Math.max(bottom,y);
      }
    }
    return {area,left,right,top,bottom};
  }
  const closed=await coverage(choice?.45:3.5,false);assert.equal(closed.area,0,'Coupon showed before readiness');
  const rise=[];
  const times=choice?[1.39,1.51,1.65,1.74,1.82,1.90,2.02]:[5.95,6.05,6.12,6.18,6.24,6.3,6.37];
  for(const time of times){
    const visible=await coverage(time,false),withoutFront=await coverage(time,true);
    rise.push({time,visiblePixels:visible.area,depthOccludedPixels:withoutFront.area-visible.area});
  }
  assert.ok(rise.some(s=>s.depthOccludedPixels>50),'Gift front did not physically clip the rising ticket');
  assert.ok(rise.some(s=>s.visiblePixels>30&&s.depthOccludedPixels>10),'Coupon was never partially visible behind the wall');
  const center=await coverage(choice?3.54:7.2,false);
  const w=center.right-center.left+1,h=center.bottom-center.top+1;
  assert.ok(Math.abs((center.left+center.right)/2-width/2)<2&&Math.abs((center.top+center.bottom)/2-height/2)<2,'Final coupon is off center');
  assert.ok(Math.abs(w/width-.31)<.006&&Math.abs(w/h-2)<.04,'Final coupon differs from the Home claim footprint');
  assert.ok(center.area/(w*h)>.975,'Final coupon was obscured by the ornament');
  const proof={passed:true,selectedGift:choice||null,viewport:[width,height],closed,rise,center,widthFraction:w/width,filledFraction:center.area/(w*h)};
  fs.writeFileSync(path.join(out,'coupon-occlusion.json'),JSON.stringify(proof,null,2));
  console.log(JSON.stringify(proof));
  const movie=path.join(out,'Christmas-tree-and-gift-reveal.mp4');
  const encoder=spawn(ffmpeg,['-y','-hide_banner','-loglevel','error','-f','image2pipe','-framerate','30','-i','pipe:0','-pix_fmt','yuv420p','-an','-c:v','libx264','-preset','fast','-crf','17','-movflags','+faststart',movie],{windowsHide:true,stdio:['pipe','ignore','inherit']});
  const done=once(encoder,'close');
  try{
    for(let n=0;n<(choice?144:156);n++){
      await page.evaluate(t=>window.TaC9HoneySplash.seek(t),(choice?0:3)+n/30);
      const snap=await capture.send('Page.captureScreenshot',{format:'png',fromSurface:true,optimizeForSpeed:true,clip:{x:0,y:0,width,height,scale:1}});
      if(!encoder.stdin.write(Buffer.from(snap.data,'base64')))await once(encoder.stdin,'drain');
    }
    encoder.stdin.end();assert.equal((await done)[0],0,'Gift preview export failed');
  }finally{if(encoder.exitCode===null)encoder.kill();}
};
