const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const {chromium}=require('playwright');
const project=path.resolve(__dirname,'..');
const ui=path.resolve(process.argv[2]);
const cues=JSON.parse(fs.readFileSync(path.join(project,'src/christmas-media/christmas-santa-invitation.json'),'utf8'));
const expected=['Pick your present!','One might have a free optimization in it.','Good luck!'];
assert.deepEqual(cues.cues.map(c=>c.text),expected);
const markup='<html data-tac9-theme="christmas"><link rel="stylesheet" href="honey-startup.css"><body><main class="app"></main><div id="bootSplash"><iframe id="bootHoneyFrame" data-src="scene.html"></iframe><section hidden id="christmasGiftChoices"><div class="gift-stage"><button data-gift-choice="claret">Burgundy</button></div><button data-gift-skip>Skip</button></section></div><script src="state.js"></script><script src="honey-startup.js"></script>';
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.TAC9_QA_BROWSER_PATH||undefined,args:['--autoplay-policy=no-user-gesture-required']});
  try {
    async function run(mode){
      const context=await browser.newContext();
      const page=await context.newPage();
      const fetched=[];
      await page.route('http://suite.test/**',async route=>{
        const url=new URL(route.request().url());
        if(url.pathname==='/')return route.fulfill({contentType:'text/html',body:markup});
        if(url.pathname==='/scene.html')return route.fulfill({contentType:'text/html',body:'<script>parent.postMessage({source:"tac9-honey-globe",command:"gift-choices-ready"},location.origin)</script>'});
        if(url.pathname==='/state.js')return route.fulfill({path:path.join(ui,'assets/christmas-gift-state.js')});
        if(url.pathname.startsWith('/honey-splash/')){fetched.push(path.basename(url.pathname));return route.fulfill({path:path.join(project,'src/christmas-media',path.basename(url.pathname))});}
        return route.fulfill({path:path.join(project,'src',path.basename(url.pathname))});
      });
      await page.addInitScript(mode=>{
        window.chrome=window.chrome||{};window.chrome.webview={postMessage:()=>{}};
        if(mode==='return')localStorage.setItem('tac9.christmasGift.2026.round2.pick',JSON.stringify({phase:'picked',gift:'claret'}));
        if(mode==='blocked')HTMLMediaElement.prototype.play=function(){return Promise.reject(new DOMException('Autoplay refused','NotAllowedError'));};
        if(mode==='muted'){const play=HTMLMediaElement.prototype.play;HTMLMediaElement.prototype.play=function(){this.muted=true;return play.call(this);};}
      },mode);
      await page.goto('http://suite.test/');
      if(mode==='return'){
        await page.waitForTimeout(400);assert.equal(await page.locator('.santa-invitation').count(),0);assert.equal(fetched.length,0);
      }else{
        const words=page.locator('.santa-invitation:not([hidden]) span');
        await words.first().waitFor();
        await page.evaluate(()=>{window.capturedVoice=document.querySelector('audio[data-santa-invitation]');});
        if(mode==='skip')await page.locator('[data-gift-skip]').click();
        else if(mode==='pick')await page.locator('[data-gift-choice]').click();
        else {
          for(let i=0;i<3;i++){
            await page.waitForFunction(text=>document.querySelector('.santa-invitation:not([hidden]) span')?.textContent===text,expected[i],{timeout:9000});
            const t=await page.evaluate(()=>window.capturedVoice.currentTime);
            if(i>0 && mode!=='blocked')assert.ok(t>=cues.cues[i].start-.08 && t<cues.cues[i].end);
          }
          if(mode!=='blocked')assert.equal(await page.evaluate(()=>capturedVoice.muted),mode==='muted');
          await page.waitForFunction(()=>!document.querySelector('.santa-invitation'),null,{timeout:3000});
        }
        assert.equal(await page.evaluate(()=>capturedVoice.paused&&!capturedVoice.getAttribute('src')&&!document.querySelector('.santa-invitation')),true);
      }
      await context.close();return mode;
    }
    for(const r of await Promise.all(['normal','blocked','muted','pick','skip','return'].map(run)))console.log('PASS Santa invitation '+r);
  }finally{await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
