'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require('playwright');
const root=path.resolve(__dirname,'../build/v3/payload/TaC9/PremiumUI');
const html=fs.readFileSync(path.join(root,'index.html'),'utf8');
const campaign='christmas-2026-round-2';
const key='tac9.christmasGift.2026.round2.pick';
assert.match(html,/<meta name="tac9-ticket-mode" content="archive">/);
assert.doesNotMatch(html,/src="\.\/assets\/christmas-gift(-state)?\.js"/);
const markup=html.match(/<aside id="christmasGift"[\s\S]*?<\/aside>/)[0];
const actions=html.match(/<button type="button" id="homeChristmasTicket"[\s\S]*?<\/button>/)[0];
const entry='http://suite.test/';
const id='#archivedChristmasTicket';
const btn='#homeChristmasTicket';
const out=process.argv[2];
const fixture=(prize='discount',redeemed=false)=>({type:'christmasGiftLookup',campaign,prize,
  claimCode:(prize==='discount'?'TAC9-R2-50-':'TAC9-R2-WIN-')+'0123456789ABCDEF'.repeat(2),redeemed,status:'ok'});
(async()=>{
 const browser=await chromium.launch({headless:true,executablePath:process.env.TAC9_QA_BROWSER_PATH || undefined});
 const errors=[];
 try {
  for(const [theme,stored,width,height] of [['classic',true,1366,768],['classic',false,820,540],['christmas',true,1920,1080]]) {
   const page=await browser.newPage({viewport:{width,height}});
   page.setDefaultTimeout(3500);
   page.on('pageerror',e=>errors.push(e.message));
   await page.route('**/*',route=>{
    const url=new URL(route.request().url());
    if(url.origin!=='http://suite.test')return route.abort();
    if(url.pathname==='/')return route.fulfill({contentType:'text/html',body:'<!DOCTYPE html><html data-tac9-theme="'+theme+'"><head><link rel="stylesheet" href="assets/christmas-gift.css"><link rel="stylesheet" href="assets/christmas-ticket-archive.css"></head><body style="background:#10141c;color:#fff" data-risk-pending><div id="bootSplash"></div><button id="notificationsButton">Bell</button>'+actions+markup+'<script src="assets/christmas-ticket-archive.js"></script></body></html>'});
    return route.fulfill({path:path.join(root,'assets',path.basename(url.pathname))});
   });
   await page.addInitScript(({stored,key})=>{
    window.chrome=window.chrome||{};
    window.messages=[];
    window.chrome.webview={postMessage:s=>messages.push(JSON.parse(s)),addEventListener:(_,fn)=>window.reply=data=>fn({data})};
    Object.defineProperty(navigator,'clipboard',{value:{writeText:async s=>{window.copied=s;}}});
    if(stored)localStorage.setItem(key,JSON.stringify({phase:'claimed',gift:'evergreen'}));
   },{stored,key});
   await page.goto(entry);
   const pick=await page.evaluate(k=>localStorage.getItem(k),key);
   await page.locator(btn).click();
   assert.equal(await page.evaluate(()=>messages.length),0);
   await page.evaluate(()=>{document.querySelector('#bootSplash').remove();document.body.removeAttribute('data-risk-pending');});
   if(!stored)assert.equal(await page.evaluate(()=>window.TaC9ChristmasGift.open()),false);
   const open=()=>page.locator(btn).click();
   const answer=data=>page.evaluate(data=>reply(data),data);
   const close=async()=>{await page.keyboard.press('Escape');await page.waitForFunction(()=>!document.querySelector('dialog').open && !document.querySelector('dialog code').textContent);};
   await open();
   assert.deepEqual(await page.evaluate(()=>messages),[{action:'christmasGiftLookup'}]);
   await answer(fixture());
   assert.equal(await page.locator(id+' code').textContent(),fixture().claimCode);
   await page.locator('[data-gift-copy]').click();
   assert.equal(await page.evaluate(()=>copied),fixture().claimCode);
   assert.equal(await page.locator(id+' a').getAttribute('href'),'https://discord.gg/3nrUffpVzt');
   assert.equal(await page.locator(id+' [data-gift-code-overlay]').textContent(),fixture().claimCode);
   await page.waitForFunction(()=>document.querySelector('dialog img').naturalWidth>0);
   assert.ok(await page.locator(id).evaluate(el=>el.scrollWidth<=el.clientWidth));
   if(out&&stored&&theme==='classic')await page.locator(id).screenshot({path:path.join(out,'simulated-coupon.png')});
   await close();
   // A verified lookup also makes the ticket accessible by bell for this session.
   assert.ok(await page.evaluate(()=>window.TaC9ChristmasGift.open()));
   await answer(fixture('free-opti'));
   assert.equal(await page.locator(id+' code').textContent(),fixture('free-opti').claimCode);
   assert.match(await page.locator(id+' img').getAttribute('src'),/free-opti/);
   await close();
   for(const data of [fixture('discount',true),fixture('free-opti',true),{type:'christmasGiftLookup',campaign,status:'missing'}]){
    await open();await answer(data);
    assert.ok(await page.locator('[data-gift-copy]').isHidden());
    assert.equal(await page.locator(id+' code').textContent(),'');
    assert.match(await page.locator(id).innerText(),data.redeemed?/already been redeemed/i:/No coupon found/i);
    await close();
   }
   for(const data of [{...fixture(),campaign:'christmas-2026'},{...fixture(),prize:'free-opti'}, {type:'christmasGiftLookup',campaign,status:'unavailable',reason:'connection'}]){
    await open();await answer(data);
    assert.ok(await page.locator('[data-gift-draw-retry]').isVisible());
    assert.equal(await page.locator(id+' code').textContent(),'');
    await page.locator('[data-gift-draw-retry]').click();
    await answer(fixture());
    assert.ok(await page.locator(id+' code').isVisible());
    await close();
   }
   await open();await close();await answer(fixture());
   assert.equal(await page.locator(id+' code').textContent(),'');
   assert.ok(await page.evaluate(()=>messages.every(m=>m.action==='christmasGiftLookup' && Object.keys(m).length===1)));
   assert.equal(await page.evaluate(k=>localStorage.getItem(k),key),pick);
   assert.ok(!(await page.evaluate(()=>JSON.stringify(localStorage))).includes('TAC9-R2-'));
   await page.close();
   console.log('PASS',theme,stored?'previous pick':'cleared profile',width,height);
  }
  assert.deepEqual(errors,[]);
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
