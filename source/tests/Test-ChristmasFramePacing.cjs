// Real full Suite host, actual movie decoder and presentation callbacks. Optional fault injection
// changes reported drop counters for one high-resolution idle to exercise the recovery path.
const fs=require('node:fs'),path=require('node:path'),http=require('node:http'),assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const {pathToFileURL}=require('node:url');
const {chromium}=require('playwright');
const project=path.resolve(__dirname,'..'),root=path.join(project,'build/v3/payload/TaC9/PremiumUI');
const candidate=process.argv.includes('--candidate'),stress=process.argv.includes('--force-drops');
const stressBranch=process.argv.includes('--force-branch-drops'),delayHost=process.argv.includes('--delay-host');
const captureFade=process.argv.includes('--capture-fade');
const heights=process.argv.includes('--1440')?[1440]:process.argv.includes('--2160')?[2160]:[1440,2160];
const output=process.argv[2];
const overrides={'splash-startup.js':'honey-startup.js','honey-startup.css':'honey-startup.css','honey-splash/christmas-player.js':'honey-video/christmas-player.js','honey-splash/index.html':'honey-video/index.html','honey-splash/picker-motion.js':'christmas-studio/picker-motion.js'};
const types={'.js':'text/javascript','.css':'text/css','.html':'text/html','.mp4':'video/mp4','.jpg':'image/jpeg','.png':'image/png','.webp':'image/webp','.woff2':'font/woff2','.svg':'image/svg+xml'};
function serve(req,res){
  let rel=decodeURIComponent(new URL(req.url,'http://localhost').pathname).slice(1)||'index.html';
  let file=path.resolve(root,rel);
  if(!file.startsWith(root+path.sep)){res.writeHead(403).end();return;}
  if(candidate&&overrides[rel])file=path.join(project,'src',overrides[rel]);
  try{
    const len=fs.statSync(file).size;let start=0,end=len-1;
    const range=/^bytes=(\d+)-(\d*)/.exec(req.headers.range||'');
    if(range){start=Number(range[1]);if(range[2])end=Math.min(end,Number(range[2]));}
    res.writeHead(range?206:200,{'Content-Type':types[path.extname(file)]||'application/octet-stream','Accept-Ranges':'bytes','Content-Length':end-start+1,...(range?{'Content-Range':'bytes '+start+'-'+end+'/'+len}:{})});
    const input=fs.createReadStream(file,{start,end});res.on('close',()=>input.destroy());input.pipe(res);
  }catch{res.writeHead(404).end();}
}
async function measure(browser,port,height){
  const context=await browser.newContext({viewport:{width:height*16/9,height},deviceScaleFactor:1});
  const page=await context.newPage(),requests=new Set(),events=[],couponCues=[];let reveal=null;
  const devtools=await context.newCDPSession(page);await devtools.send('Media.enable');
  const decoder=new Set();devtools.on('Media.playerPropertiesChanged',({properties})=>{for(const p of properties)if(/VideoDecoder|hardware/i.test(p.name))decoder.add(p.name+'='+p.value);});
  page.on('request',r=>{if(r.url().includes('.mp4'))requests.add(path.posix.basename(new URL(r.url()).pathname));});
  await page.exposeBinding('reportMedia',(_,row)=>events.push(row));
  await page.exposeBinding('recordReveal',(_,state)=>{if(state)reveal=state;});
  await page.exposeBinding('recordCouponCue',(_,data)=>couponCues.push(data));
  await context.addInitScript(({force,branch,delay})=>{
    if(window===top){
      localStorage.setItem('tac9.suite.appearance.v1','christmas');
      addEventListener('message',e=>{
        if(e.data?.command==='coupon-emerging'&&e.data.source==='tac9-honey-globe')window.recordCouponCue(e.data);
        if(e.data?.command==='reveal-start'||e.data?.command==='handoff-complete'){
          const state=document.getElementById('bootHoneyFrame')?.contentWindow?.TaC9HoneySplash?.state;
          if(state)window.recordReveal(state);
        }
      },true);
      return;
    }
    if(!location.pathname.includes('honey-splash'))return;
    addEventListener('message',event=>{
      if(event.source!==parent||event.data?.source!=='tac9-suite-honey-host'||!delay)return;
      if(event.data.command==='desktop-ready'&&!window.releaseNativeReady){event.stopImmediatePropagation();return;}
      if(event.data.command==='gift-choice')setTimeout(()=>{
        window.releaseNativeReady=true;
        dispatchEvent(new MessageEvent('message',{source:parent,origin:location.origin,data:{source:'tac9-suite-honey-host',command:'desktop-ready'}}));
      },1050);
    },true);
    addEventListener('message',event=>{
      if(event.data?.command==='dispose')window.recordReveal(window.TaC9HoneySplash?.state);
    },true);
    if(force||branch){
      const original=HTMLVideoElement.prototype.getVideoPlaybackQuality;
      HTMLVideoElement.prototype.getVideoPlaybackQuality=function(){
        const q=original.call(this);
        const target=force?/christmas-idle-2160/:/christmas-pick-tartan-2160/;
        return target.test(this.currentSrc)?{totalVideoFrames:q.totalVideoFrames,droppedVideoFrames:Math.ceil(q.totalVideoFrames*.38)}:q;
      };
    }
    const seen=new WeakSet();
    document.addEventListener('loadeddata',event=>{
      const v=event.target;
      if(!(v instanceof HTMLVideoElement)||seen.has(v))return;
      seen.add(v);
      function frame(now,m){
        const q=v.getVideoPlaybackQuality();
        const shown=(v.id==='scene'||v.id==='idleScene')&&v.style.opacity==='1';
        window.reportMedia({now,media:m.mediaTime,src:v.currentSrc.split('/').pop(),shown,presented:m.presentedFrames,total:q.totalVideoFrames,drop:q.droppedVideoFrames});
        if(v.isConnected)v.requestVideoFrameCallback(frame);
      }
      v.requestVideoFrameCallback(frame);
    },true);
  },{force:stress,branch:stressBranch,delay:delayHost});
  try{
    await page.goto('http://127.0.0.1:'+port+'/index.html',{waitUntil:'domcontentloaded'});
    const choice=page.locator('[data-gift-choice="tartan"]');await choice.waitFor({state:'visible',timeout:22000});
    await page.waitForTimeout(height===2160?11750:9600);
    const before=await page.evaluate(()=>document.querySelector('#bootHoneyFrame').contentWindow.TaC9HoneySplash.state);
    const gpu=await page.evaluate(()=>{const gl=document.createElement('canvas').getContext('webgl2'),d=gl?.getExtension('WEBGL_debug_renderer_info');return d?gl.getParameter(d.UNMASKED_RENDERER_WEBGL):null;});
    const preClick=[...requests];assert.ok(preClick.every(s=>s.startsWith('christmas-idle')),'Unselected present was prefetched.');
    // Snapshot the live child state through the parent event, before the iframe is disposed.
    await page.evaluate(()=>addEventListener('message',event=>{
      if(event.data?.command==='handoff-complete')window.recordReveal(document.getElementById('bootHoneyFrame').contentWindow.TaC9HoneySplash.state);
    },true));
    await choice.click();
    let warm=null;
    if(delayHost){
      await page.waitForTimeout(500);
      warm=await page.evaluate(()=>{const win=document.getElementById('bootHoneyFrame').contentWindow,v=win.document.getElementById('scene');return {hostReady:win.TaC9HoneySplash.state.hostReady,paused:v.paused,selected:v.currentSrc,time:v.currentTime,ready:v.readyState};});
      assert.ok(!warm.hostReady&&warm.paused&&warm.time>=0&&warm.time<.45&&warm.ready>=2&&warm.selected.includes('pick-tartan'),'Chosen branch was not warmed in place before native readiness');
    }
    let transfer=null;
    if(captureFade){
      const sharp=require('sharp');
      await page.waitForFunction(()=>window.TaC9Splash.state.handoff!==null);
      transfer=[];
      const deadline=Date.now()+1150;
      while(Date.now()<deadline){
        const opacity=await page.evaluate(()=>{
          const boot=document.getElementById('bootSplash'),win=document.getElementById('bootHoneyFrame')?.contentWindow;
          return {parent:boot?+getComputedStyle(boot).opacity:0,child:win?+win.getComputedStyle(win.document.getElementById('movieSurface')).opacity:null};
        });
        const jpg=await page.screenshot({type:'jpeg',quality:45});
        const raw=await sharp(jpg).resize(48,27).removeAlpha().raw().toBuffer();
        let light=0;
        for(let i=0;i<raw.length;i+=3)if(Math.min(raw[i],raw[i+1],raw[i+2])>235)light++;
        transfer.push({...opacity,nearWhiteFraction:light/(48*27)});
      }
      assert.ok(transfer.filter(f=>f.parent>0&&f.parent<1&&f.child===1).length>=2,'No intermediate parent fades over the opaque movie were captured.');
      assert.ok(transfer.every(f=>f.nearWhiteFraction<.9),'Full-screen white frame during live handoff: '+JSON.stringify(transfer));
    }
    await page.waitForFunction(()=>!document.querySelector('#bootSplash'),{},{timeout:22000});
    const groups={};
    for(const row of events){(groups[row.src]??=[]).push(row);}
    function summary(samples){
      if(samples.length<2)return {callbacks:samples.length};
      const a=samples[0],b=samples.at(-1),gaps=samples.slice(1).map((s,i)=>s.now-samples[i].now).sort((x,y)=>x-y);
      const seam=samples.findIndex((s,i)=>i&&s.media<samples[i-1].media);
      return {callbacks:samples.length,presentedFrames:b.presented-a.presented,elapsedMs:b.now-a.now,approxPresentedFPS:1000*(b.presented-a.presented)/(b.now-a.now),total:b.total-a.total,dropped:b.drop-a.drop,p95CallbackGapMs:gaps[Math.floor(gaps.length*.95)],maxCallbackGapMs:gaps.at(-1),seam:seam>0?{before:samples[seam-1].media,after:samples[seam].media,gapMs:samples[seam].now-samples[seam-1].now}:null};
    }
    assert.ok(Object.keys(groups).some(n=>n.includes('pick-tartan')),'The selected film never presented a frame.');
    if(stress)assert.ok(before.activeQuality<2160,'Drop-injected idle did not adapt.');
    if(stressBranch)assert.ok(reveal?.qualityChanges.some(c=>c.kind==='selected'&&c.phaseError<=.033),'Drop-injected selected film did not make a phase-matched switch: '+JSON.stringify({reveal,requests:[...requests],warm}));
    if(!stress&&!stressBranch)assert.equal(before.activeQuality,height,'Healthy idle should retain its native resolution');
    assert.ok([...requests].every(s=>/christmas-(?:idle|pick-tartan)/.test(s)));
    if(reveal&&Object.hasOwn(reveal,'couponEmerging')){
      assert.equal(couponCues.length,1,'The selected-film Christmas interlude should announce once');
      assert.ok(couponCues[0].gift==='tartan'&&couponCues[0].mediaTime>=1.23&&couponCues[0].mediaTime<1.53);
    }
    const firstOpen=events.find(r=>r.shown&&r.src.includes('pick-tartan'));
    const lastIdle=events.filter(r=>r.shown&&r.src.includes('idle')&&r.now<=firstOpen.now).at(-1);
    assert.ok(lastIdle,'Expected a displayed idle frame before the selected movie');
    const continuation={lastVisibleIdleTime:lastIdle.media,firstVisibleSelectionTime:firstOpen.media,visibleFrameGapMs:firstOpen.now-lastIdle.now};
    const motionPath=candidate?path.join(project,'src/christmas-studio/picker-motion.js'):path.join(root,'honey-splash/picker-motion.js');
    if(fs.existsSync(motionPath)){
      const {giftEntryTime}=await import(pathToFileURL(motionPath).href);
      continuation.expectedEntryTime=giftEntryTime(lastIdle.media/8);
      continuation.entryDifference=Math.abs(firstOpen.media-continuation.expectedEntryTime);
      assert.ok(continuation.entryDifference<=.095,'Selection moved away from the presented idle pose: '+JSON.stringify(continuation));
    }
    const media=Object.fromEntries(Object.entries(groups).map(([key,s])=>{
      const bytes=fs.readFileSync(path.join(root,'honey-splash',key));
      return [key,{sha256:createHash('sha256').update(bytes).digest('hex'),bytes:bytes.length,...summary(s)}];
    }));
    return {height,forcedDrops:stress,forcedBranchDrops:stressBranch,before,warm,reveal,couponCues,transfer,gpu,decoder:[...decoder],preClick,requests:[...requests],continuation,media};
  }finally{await context.close();}
}
module.exports = {serve};
if (require.main === module) (async()=>{
  const server=http.createServer(serve);await new Promise(r=>server.listen(0,'127.0.0.1',r));
  const browser=await chromium.launch({executablePath:'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe',headless:true,args:['--use-angle=d3d11','--autoplay-policy=no-user-gesture-required','--disable-renderer-backgrounding','--disable-background-timer-throttling']});
  try{const runs=[];for(const h of heights){const row=await measure(browser,server.address().port,h);runs.push(row);console.log(JSON.stringify(row));}if(output)fs.writeFileSync(output,JSON.stringify({browser:browser.version(),runs},null,2));}
  finally{await browser.close();server.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
