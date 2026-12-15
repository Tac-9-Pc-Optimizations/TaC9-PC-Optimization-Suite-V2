// Run against the staged WebView with a read-only, synthetic native bridge.
// TAC9_UI_ROOT can supply just the two notification modules before restaging.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const {chromium} = require('playwright');
const {serve} = require('./Test-ChristmasFramePacing.cjs');
const project = path.resolve(__dirname, '..');
const modules = process.env.TAC9_UI_ROOT;
const output = path.join(project,'test-artifacts/nvidia-launch-notice');
assert.ok(!process.argv.includes('--candidate'),'This test uses only the staged Suite assets.');
const key = 'tac9.nvidiaProfile.13.0.31.4.seen';
const nvidia = {name:'NVIDIA GeForce RTX 4090',vendor:'NVIDIA',driver:'617.42'};
const amd = {name:'AMD Radeon Graphics',vendor:'AMD',driver:'32.0.31000.101'};
const cases = [
  ['installed',[nvidia],'npi'],
  ['mixed',[amd,{...nvidia,driver:'32.0.16.1742'}],'npi'],
  ['different',[{...nvidia,driver:'621.40'}],'gpuChoose'],
  ['unknown',[{...nvidia,driver:null}],'gpuChoose'],
  ['basic',[{name:'Microsoft Basic Display Adapter',vendor:'Microsoft',nvidiaHardware:true,driver:'10.0.16.1742'}],'gpuChoose'],
  ['not-nvidia',[amd],null],
  ['pending-ticket',[nvidia],'npi'],
  ['offline-ticket',[nvidia],'npi'],
  ['prior-ticket',[nvidia],'npi'],
  ['classic',[{...nvidia,driver:'32.0.16.2124'}],'gpuChoose']
];
async function test(browser,port,[id,gpus,action]){
  const context=await browser.newContext({viewport:{width:id==='mixed'?1280:1650,height:900}});
  await context.route(url=>url.hostname!=='127.0.0.1',route=>route.abort());
  if(modules) for(const file of ['premium-dashboard.js','christmas-gift.js']){
    await context.route(url=>url.origin==='http://127.0.0.1:'+port && url.pathname==='/assets/'+file,route=>
      route.fulfill({path:path.resolve(modules,'assets',file),contentType:'text/javascript'}));
  }
  await context.addInitScript(({id,gpus})=>{
    if(window!==top)return;
    localStorage.setItem('tac9.suite.appearance.v1',id==='classic'?'classic':'christmas');
    const phase=id==='prior-ticket'?'presented':id.endsWith('ticket')?'picked':'skipped';
    const giftKey='tac9.christmasGift.2026.round2.pick';
    if(!localStorage.getItem(giftKey))localStorage.setItem(giftKey,JSON.stringify({phase,gift:phase==='skipped'?'':'evergreen'}));
    const listeners=[];
    window.receiveTestMessage=data=>listeners.forEach(fn=>fn({data}));
    window.testActions=[];
    window.draws=[];
    window.chrome=window.chrome||{};
    window.chrome.webview={
      addEventListener:(type,fn)=>{if(type==='message')listeners.push(fn);},
      postMessage:raw=>{
        const data=typeof raw==='string'?JSON.parse(raw):raw;
        if(data.action==='splashReady')setTimeout(()=>window.TaC9Splash.startIntro(),20);
        if(data.action==='run')window.testActions.push(data);
        if(data.action==='christmasGiftDraw')window.draws.push(data.gift);
        if(data.key==='dashboardSnapshot')setTimeout(()=>window.receiveTestMessage({type:'query',success:true,key:data.key,data:{windows:{edition:'Windows 11'},gpus}}),20);
      }
    };
    addEventListener('DOMContentLoaded',()=>{
      document.body.setAttribute('data-risk-pending','');
      setTimeout(()=>window.receiveTestMessage({type:'boot',value:100,stage:'Ready',message:'Ready',done:true}),150);
    });
  },{id,gpus});
  const page=await context.newPage(),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(16000);
  const notice=page.locator('#nvidiaProfileNotice');
  const marker=()=>page.evaluate(k=>localStorage.getItem(k),key);
  const accept=()=>page.evaluate(()=>{
    document.body.removeAttribute('data-risk-pending');
    window.dispatchEvent(new Event('tac9-risk-accepted'));
  });
  try{
    await page.goto('http://127.0.0.1:'+port+'/index.html?safeSplash=1',{waitUntil:'domcontentloaded'});
    await page.waitForSelector('#dashboardFacts:not([hidden])',{state:'attached'});
    await page.waitForSelector('#bootSplash',{state:'detached'});
    await page.evaluate(()=>window.TaC9ChristmasHomeArrival);
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    assert.equal(await notice.isVisible(),false,'Risk notice takes precedence over driver information.');
    assert.equal(await marker(),null,'A covered NVIDIA notice must not count as seen.');
    assert.deepEqual(await page.evaluate(()=>window.draws),[],'No gift draw before acceptance.');
    assert.equal(await page.locator('#christmasGift').isVisible(),false);
    await accept();
    assert.deepEqual(await page.evaluate(()=>window.draws),id.endsWith('ticket')?['evergreen']:[]);
    if(id==='pending-ticket'||id==='offline-ticket'){
      assert.equal(await notice.isVisible(),false);
      assert.equal(await marker(),null);
      await page.evaluate(offline=>window.receiveTestMessage(offline
        ?{type:'christmasGiftDraw',status:'unavailable',reason:'connection'}
        :{type:'christmasGiftDraw',status:'ok',campaign:'christmas-2026-round-2',gift:'evergreen',prize:'discount',redeemed:false,claimCode:'TAC9-R2-50-'+'0'.repeat(32)}),id==='offline-ticket');
      if(id==='pending-ticket'){
        await page.waitForSelector('#christmasGift',{state:'visible'});
        assert.equal(await notice.isVisible(),false);
        assert.equal(await marker(),null);
        await page.locator('[data-gift-dismiss]').click();
      }
    }
    if(!action){
      assert.equal(await notice.isVisible(),false);
      assert.equal(await marker(),null);
      return;
    }
    await notice.waitFor({state:'visible'});
    await page.waitForFunction(k=>localStorage.getItem(k)==='1',key);
    assert.equal(await notice.getAttribute('data-operation'),action);
    assert.match(await page.locator('#nvidiaProfileMessage').textContent(),/617\.42/);
    assert.equal(await page.locator('#nvidiaDriverAction').isDisabled(),action==='npi');
    assert.equal(await page.locator('#nvidiaProfileAction').isDisabled(),id==='basic');
    if(['installed','different','classic','mixed'].includes(id))await notice.screenshot({path:path.join(output,id+'.png')});
    const box=await notice.evaluate(el=>({w:el.clientWidth,s:el.scrollWidth,children:[...el.children].map(c=>[c.tagName,c.clientWidth,c.scrollWidth,getComputedStyle(c).width])}));
    assert.ok(box.s<=box.w+1,JSON.stringify(box));
    if(id==='installed'){
      await page.locator('#nvidiaProfileDismiss').click();
      assert.equal(await notice.isVisible(),false);
      await page.reload({waitUntil:'domcontentloaded'});
      await page.waitForSelector('#dashboardFacts:not([hidden])',{state:'attached'});
      await page.waitForSelector('#bootSplash',{state:'detached'});
      await page.evaluate(()=>window.TaC9ChristmasHomeArrival);
      assert.equal(await notice.isVisible(),false);
      await accept();
      assert.equal(await notice.isVisible(),false);
    } else {
      if(id==='different'){
        await page.locator('#nvidiaProfileAction').click();
        await page.waitForSelector('#confirmOverlay:not([hidden])');
        assert.equal(await page.evaluate(()=>window.TaC9Workspace.state.confirmation.key),'npi');
        await page.keyboard.press('Escape');
        await page.locator('.nav-button[data-view=home]').click();
        await page.locator('#nvidiaDriverAction').click();
        await page.evaluate(()=>{window.TaC9Workspace.state.confirmation.payload={};});
        await page.locator('#confirmAccept').click();
        assert.deepEqual(await page.evaluate(()=>window.testActions),[]);
        await page.locator('.nav-button[data-view=home]').click();
      }
      await page.locator(action==='npi'?'#nvidiaProfileAction':'#nvidiaDriverAction').click();
      await page.waitForSelector('#confirmOverlay:not([hidden])');
      assert.equal(await page.evaluate(()=>window.TaC9Workspace.state.confirmation.key),action);
      assert.equal(await page.locator('.view.active').getAttribute('data-screen'),'gpu');
      assert.deepEqual(await page.evaluate(()=>window.testActions),[]);
      if(action==='gpuChoose'){
        const explanation = await page.locator('#confirmMessage').textContent();
        for(const word of ['617.42','DDU','Restart Windows','separately'])assert.ok(explanation.includes(word),word);
      }
      await page.locator('#confirmAccept').click();
      assert.deepEqual(await page.evaluate(()=>window.testActions),[{action:'run',key:action,payload:action==='npi'?{}:{nvidiaUpdate:'617.42-driver-only'}}]);
      if(action==='gpuChoose'){
        assert.match(await page.locator('#operationDescription').textContent(),/617\.42/);
        await page.evaluate(()=>window.receiveTestMessage({type:'operationResult',key:'gpuChoose',success:true,message:'Installed driver 617.42',data:{driverOnly:true,driver:'617.42',audit:{driverInstalled:true}}}));
        assert.equal(await page.locator('#nvidiaDriverAction').isDisabled(),true);
        assert.doesNotMatch(await page.locator('#gpuLastResult').textContent(),/NVIDIA profile|Display settings/);
      }
    }
    assert.deepEqual(errors,[]);
  }catch(e){
    console.error(id, errors.slice(0,3));
    throw e;
  }finally{await context.close();}
}
(async()=>{
  fs.mkdirSync(output,{recursive:true});
  const server=http.createServer(serve);
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const browser=await chromium.launch({headless:true,executablePath:process.env.TAC9_TEST_BROWSER||'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe'});
  try{
    const passed=[];
    for(const scenario of cases){
      await test(browser,server.address().port,scenario);
      passed.push(scenario[0]);
      console.log('OK',scenario[0]);
    }
    fs.writeFileSync(path.join(output,'proof.json'),JSON.stringify({staged:!modules,passed,realGpuActions:0,productionDraws:0},null,2));
  }finally{await browser.close();server.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
