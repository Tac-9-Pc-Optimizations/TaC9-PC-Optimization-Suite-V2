const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {chromium} = require('playwright');
const assets = path.join(path.resolve(process.argv[2]), 'assets');
const html = fs.readFileSync(path.join(assets, '..', 'index.html'), 'utf8');
const ticket = html.match(/<aside id="christmasGift"[\s\S]*?<\/aside>/)[0];
const homeButton=html.match(/<button type="button" id="homeChristmasTicket"[\s\S]*?<\/button>/)[0];
const homeStatus=html.match(/<span id="homeChristmasTicketStatus"[^>]*><\/span>/)[0];
const campaign = 'christmas-2026-round-2';
const offer = (winner=false, redeemed=false)=>({campaign,type:'christmasGiftDraw',status:'ok',gift:'evergreen',
  prize:winner?'free-opti':'discount',redeemed,claimCode:(winner?'TAC9-R2-WIN-':'TAC9-R2-50-')+'1'.repeat(32)});
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.TAC9_QA_BROWSER_PATH||undefined});
  try {
    const context=await browser.newContext({viewport:{width:1280,height:720}});
    const page=await context.newPage();
    await page.context().route('http://suite.test/**',route=>{
      const u=new URL(route.request().url());
      if (u.pathname==='/') return route.fulfill({contentType:'text/html',body:'<html data-tac9-theme="christmas"><link rel="stylesheet" href="assets/christmas-gift.css"><body><button id="notificationsButton"></button>'+homeButton+homeStatus+ticket+'</body></html>'});
      const name=path.basename(u.pathname);
      return route.fulfill({path:path.join(assets,name)});
    });
    await page.goto('http://suite.test/');
    await page.evaluate(()=>{
      window.chrome=window.chrome||{};
      window.chrome.webview={addEventListener:(_,fn)=>window.receiveGift=payload=>fn({data:payload}),postMessage:s=>{window.lastAction=JSON.parse(s).action;}};
      localStorage.setItem('tac9.christmasGift.2026.result', JSON.stringify({claimCode:'TaC-_-9 Christmas23'}));
    });
    await page.addScriptTag({url:'http://suite.test/assets/christmas-gift-state.js'});
    await page.evaluate(()=>{window.TaC9GiftState.begin();window.TaC9GiftState.select('evergreen');});
    await page.addScriptTag({url:'http://suite.test/assets/christmas-gift.js'});
    const home=page.getByRole('button',{name:'View my Christmas ticket',includeHidden:true});
    const code=page.locator('.gift-code code'), stamp=page.locator('[data-gift-code-overlay]'), claim=page.locator('[data-gift-claim]');
    assert.equal(await code.textContent(),'');assert.equal(await claim.isVisible(),false);assert.equal(await page.locator('#homeChristmasTicket').isVisible(),true,'saved pick exposes recovery once Home is ready');
    for(const status of ['unavailable','preview']){
      await page.evaluate(s=>window.receiveGift({type:'christmasGiftDraw',status:s}),status);
      assert.equal(await code.textContent(),'');assert.equal(await stamp.isVisible(),false);
      assert.equal(await page.locator('.gift-ticket').getAttribute('src'),'./assets/christmas-coupon.webp');
    }
    for(const winner of [false,true]){
      const receipt=offer(winner);await page.evaluate(v=>window.receiveGift(v),receipt);
      assert.equal(await home.isVisible(),true);
      assert.equal(await stamp.textContent(),receipt.claimCode);assert.equal(await stamp.isVisible(),true);
      assert.equal(await page.locator('.gift-ticket').getAttribute('src'),winner?'./assets/christmas-free-opti.webp':'./assets/christmas-discount.webp');
      if(!winner)await claim.click();
      await page.locator('[data-gift-dismiss]').click();
      await home.focus(); await home.press('Enter');
      assert.equal(await page.locator('#christmasGift').isVisible(),true);assert.equal(await stamp.textContent(),receipt.claimCode);
      assert.equal(await home.getAttribute('aria-expanded'),'true');
      await page.keyboard.press('Escape');
      assert.equal(await page.locator('#christmasGift').isVisible(),false);
      assert.equal(await home.evaluate(el=>el===document.activeElement),true);
      await home.press('Space');
      assert.equal(await code.textContent(),receipt.claimCode);assert.equal(await page.locator('[data-gift-copy]').isEnabled(),true);
      for(const size of [{width:1280,height:720},{width:1920,height:1080},{width:2560,height:1440}]){
        await page.setViewportSize(size);
        const fits=await stamp.evaluate(el=>{const box=el.parentElement.getBoundingClientRect();const r=new Range();r.selectNodeContents(el);const text=r.getBoundingClientRect();
          return text.left>box.left+box.width*.181 && text.right<box.left+box.width*.819 && text.top>box.top+box.height*.74 && text.bottom<box.top+box.height*.89;
        });assert.equal(fits,true);
      }
    }
    await page.evaluate(v=>window.receiveGift(v),offer(true,true));
    assert.match(await page.locator('#christmasGiftInstructions').textContent(),/already been redeemed/);
    await page.evaluate(v=>window.receiveGift({...v,prize:'discount'}),offer(true));
    assert.equal(await stamp.isVisible(),false);assert.equal(await code.textContent(),'');
    for (const scenario of ['fast-draw','late-draw','arrive-before-ready','other-view','offline','returning','skip','risk-first','risk-after-arrival']) {
      const tab=await page.context().newPage();
      await tab.goto('http://suite.test/');
      await tab.evaluate(() => {
        localStorage.clear();
        const splash=document.createElement('div');splash.id='bootSplash';document.body.append(splash);
        const nav=document.createElement('nav');nav.className='nav';
        nav.innerHTML='<button class="nav-button active" data-view="home">Home</button><button class="nav-button" data-view="suite">Suite</button>';
        nav.onclick=event=>{nav.querySelector('.active')?.classList.remove('active');event.target.classList.add('active');};document.body.append(nav);
        window.TaC9ChristmasHomeArrival=new Promise(resolve=>window.landEnvelope=resolve);
        window.chrome=window.chrome||{};
        window.draws=[];
        window.chrome.webview={addEventListener:(_,fn)=>window.receiveGift=payload=>fn({data:payload}),postMessage:s=>{
          const m=JSON.parse(s); if(m.action==='christmasGiftDraw') window.draws.push(m.gift);
        }};
      });
      const gated=scenario.startsWith('risk-');
      if(gated)await tab.evaluate(()=>document.body.setAttribute('data-risk-pending',''));
      const accept=()=>tab.evaluate(()=>{
        document.body.removeAttribute('data-risk-pending');
        window.dispatchEvent(new Event('tac9-risk-accepted'));
      });
      if(scenario==='returning')await tab.evaluate(()=>localStorage.setItem('tac9.christmasGift.2026.round2.pick',JSON.stringify({phase:'claimed',gift:'evergreen'})));
      await tab.addScriptTag({url:'http://suite.test/assets/christmas-gift-state.js'});
      await tab.evaluate(kind=>{
        if(kind!=='returning'){window.TaC9GiftState.begin(); if(kind==='skip')window.TaC9GiftState.skip();else window.TaC9GiftState.select('evergreen');}
      },scenario);
      await tab.addScriptTag({url:'http://suite.test/assets/christmas-gift.js'});
      const giftOpen=()=>tab.locator('#christmasGift').isVisible();
      const reveal=()=>tab.evaluate(()=>{window.dispatchEvent(new CustomEvent('tac9:workspace-reveal'));document.getElementById('bootSplash').remove();window.dispatchEvent(new Event('tac9-startup-complete'));});
      if(scenario==='arrive-before-ready')await tab.evaluate(()=>window.landEnvelope());
      await tab.evaluate(()=>window.dispatchEvent(new Event('tac9:christmas-present-opened')));
      if(gated) {
        assert.deepEqual(await tab.evaluate(()=>window.draws),[]);
        if(scenario==='risk-first') await accept();
      }
      if(['fast-draw','arrive-before-ready'].includes(scenario))await tab.evaluate(v=>window.receiveGift(v),offer());
      assert.equal(await giftOpen(),false,scenario+' before Home');
      assert.equal(await tab.locator('#homeChristmasTicket').isVisible(),false,scenario+' before Home button');
      await reveal();
      if(scenario!=='arrive-before-ready')assert.equal(await giftOpen(),false,scenario+' before envelope arrival');
      await tab.evaluate(()=>window.landEnvelope());
      if(gated) {
        if(scenario==='risk-after-arrival') {
          await tab.evaluate(v=>window.receiveGift(v),offer());
          assert.equal(await tab.evaluate(()=>window.TaC9ChristmasGift.open()),false);
          assert.equal(await tab.evaluate(()=>window.TaC9GiftState.awaitingPresentation),true);
          assert.equal(await tab.locator('#homeChristmasTicket').isVisible(),false);
          assert.deepEqual(await tab.evaluate(()=>window.draws),[]);
          await accept();
        }
        await accept();
        assert.deepEqual(await tab.evaluate(()=>window.draws),['evergreen'],'Repeated startup signals never repeat the draw.');
        await tab.evaluate(v=>window.receiveGift(v),offer());
        await tab.waitForFunction(()=>!window.TaC9GiftState.awaitingPresentation);
      }
      if(scenario==='other-view') {
        await tab.locator('[data-view="suite"]').click();
        await tab.evaluate(v=>window.receiveGift(v),offer());
        assert.equal(await giftOpen(),false,'delayed result respects the active workspace');
        await tab.locator('[data-view="home"]').click();
        await tab.locator('#christmasGift').waitFor({state:'visible'});
      }
      if(scenario==='late-draw'||scenario==='offline') {
        assert.equal(await giftOpen(),false,scenario+' before confirmed receipt');
        await tab.evaluate(v=>window.receiveGift(v),scenario==='late-draw'?offer():{type:'christmasGiftDraw',status:'unavailable'});
      }
      assert.equal(await giftOpen(),gated || ['fast-draw','late-draw','arrive-before-ready','other-view'].includes(scenario),scenario+' after landing and receipt');
      if(scenario==='returning') {
        assert.equal(await tab.evaluate(()=>window.TaC9GiftState.claimed),true);
        assert.equal(await tab.locator('#homeChristmasTicket').isVisible(),true);
        await tab.evaluate(v=>window.receiveGift(v),offer());
        assert.equal(await giftOpen(),false,'receipt recovery never auto-opens returning ticket');
        await tab.getByRole('button',{name:'View my Christmas ticket'}).click();
        assert.equal(await tab.locator('.gift-code code').isVisible(),true);
        assert.equal(await tab.locator('[data-gift-claim]').isVisible(),false);
      } else if(scenario==='skip') assert.equal(await tab.evaluate(()=>window.TaC9ChristmasGift.open()),false);
      if(scenario==='offline') {
        await tab.evaluate(()=>window.TaC9ChristmasGift.open());
        assert.equal(await tab.locator('[data-gift-draw-retry]').isVisible(),true);
        assert.equal(await tab.locator('code').textContent(),'');
      }
      if(scenario==='skip')assert.equal(await tab.locator('#homeChristmasTicket').isVisible(),false);
      if(scenario==='offline')assert.equal(await tab.locator('#homeChristmasTicket').isVisible(),true);
      await tab.close();
    }
    // Each returned server ticket survives a page restart. Opening or reopening does not post another draw.
    for(const winner of [false,true]){
      const receipt=offer(winner);
      const tab=await context.newPage();
      await tab.goto('http://suite.test/');await tab.evaluate(()=>localStorage.clear());
      for(let launch=0; launch<2; launch++){
        if(launch)await tab.reload();
        await tab.evaluate(()=>{window.chrome=window.chrome||{};window.draws=[];window.chrome.webview={
          addEventListener:(_,fn)=>window.receiveGift=payload=>fn({data:payload}),
          postMessage:text=>{const msg=JSON.parse(text);if(msg.action==='christmasGiftDraw')window.draws.push(msg.gift);}
        };});
        await tab.addScriptTag({url:'http://suite.test/assets/christmas-gift-state.js'});
        if(!launch)await tab.evaluate(()=>{window.TaC9GiftState.begin();window.TaC9GiftState.select('evergreen');});
        await tab.addScriptTag({url:'http://suite.test/assets/christmas-gift.js'});
        assert.deepEqual(await tab.evaluate(()=>window.draws),['evergreen']);
        assert.equal(await tab.locator('#homeChristmasTicket').isVisible(),true);
        await tab.evaluate(v=>window.receiveGift(v),receipt);
        const button=tab.getByRole('button',{name:'View my Christmas ticket'});
        assert.equal(await button.isVisible(),true);
        if(!launch){await tab.locator('[data-gift-claim]').click();await tab.locator('[data-gift-dismiss]').click();}
        assert.equal(await tab.locator('#christmasGift').isVisible(),false);
        await button.click();
        assert.equal(await tab.locator('.gift-code code').textContent(),receipt.claimCode);
        assert.equal(await tab.locator('#christmasGiftTitle').textContent(),winner?'You won a free TaC9 OS Level 3 Opti!':'You won $50 off TaC9 OS Level 3 Opti!');
        assert.deepEqual(await tab.evaluate(()=>window.draws),['evergreen']);
      }
      await tab.close();
    }
    // A .2 user already picked but never received a code. Preserve that single choice
    // across interruption before paint, network errors, manual retry and subsequent reopen.
    for(const firstError of ['connection','busy','timeout','service','verification']) {
      const tab=await context.newPage();
      const receipt=offer(firstError==='busy');
      const storage='tac9.christmasGift.2026.round2.pick';
      const phase=()=>tab.evaluate(key=>JSON.parse(localStorage.getItem(key)).phase,storage);
      const bridge=async()=>{
        await tab.evaluate(()=>{window.chrome=window.chrome||{};window.draws=[];window.chrome.webview={
          addEventListener:(_,fn)=>window.receiveGift=data=>fn({data}),
          postMessage:s=>window.draws.push(JSON.parse(s))
        };});
        await tab.addScriptTag({url:'http://suite.test/assets/christmas-gift-state.js'});
        await tab.addScriptTag({url:'http://suite.test/assets/christmas-gift.js'});
      };
      await tab.goto('http://suite.test/');
      await tab.evaluate(key=>{localStorage.clear();localStorage.setItem(key,JSON.stringify({phase:'picked',gift:'evergreen'}));
        const splash=document.createElement('div');splash.id='bootSplash';document.body.append(splash);
        window.TaC9ChristmasHomeArrival=new Promise(()=>{});
      },storage);
      await bridge();await tab.evaluate(()=>window.dispatchEvent(new Event('tac9:workspace-reveal')));
      await tab.evaluate(v=>window.receiveGift(v),receipt);
      assert.equal(await phase(),'picked','a result before visible Home is still pending presentation');
      assert.equal(await tab.locator('#christmasGift').isVisible(),false);
      await tab.reload();await bridge();
      assert.equal(await phase(),'picked');
      await tab.evaluate(reason=>window.receiveGift({type:'christmasGiftDraw',status:'unavailable',reason}),firstError);
      assert.equal(await tab.locator('#homeChristmasTicketStatus').isVisible(),true);
      assert.match(await tab.locator('#homeChristmasTicketStatus').innerText(),/present is saved/i);
      assert.equal(await tab.locator('.gift-code code').textContent(),'');
      assert.equal(await tab.locator('#christmasGift').isVisible(),false);
      const button=tab.getByRole('button',{name:'View my Christmas ticket'});
      await button.click();assert.equal(await phase(),'picked','error panel is not an award');
      const retry=tab.locator('[data-gift-draw-retry]');
      assert.equal(await retry.isVisible(),true);await retry.click();
      assert.equal(await phase(),'picked');assert.equal(await retry.isVisible(),false);
      assert.deepEqual(await tab.evaluate(()=>window.draws),[{action:'christmasGiftDraw',gift:'evergreen'},{action:'christmasGiftDraw',gift:'evergreen'}]);
      await tab.evaluate(v=>window.receiveGift(v),receipt);
      await tab.waitForFunction(key=>JSON.parse(localStorage.getItem(key)).phase==='presented',storage);
      assert.equal(await tab.locator('[data-gift-code-overlay]').textContent(),receipt.claimCode);
      await tab.reload();await bridge();await tab.evaluate(v=>window.receiveGift(v),receipt);
      assert.equal(await phase(),'presented');
      assert.equal(await tab.locator('#christmasGift').isVisible(),false,'already seen but unclaimed stays manual');
      await button.click();assert.equal(await tab.locator('[data-gift-code-overlay]').textContent(),receipt.claimCode);
      await tab.close();
    }
    // Direct recovery with no manual click when the following launch succeeds.
    const resumed=await context.newPage();await resumed.goto('http://suite.test/');
    await resumed.evaluate(()=>{localStorage.setItem('tac9.christmasGift.2026.round2.pick',JSON.stringify({phase:'picked',gift:'evergreen'}));window.chrome=window.chrome||{};window.chrome.webview={addEventListener:(_,fn)=>window.receiveGift=data=>fn({data}),postMessage:()=>{}};});
    await resumed.addScriptTag({url:'http://suite.test/assets/christmas-gift-state.js'});
    await resumed.addScriptTag({url:'http://suite.test/assets/christmas-gift.js'});
    await resumed.evaluate(v=>window.receiveGift(v),offer());await resumed.locator('#christmasGift').waitFor({state:'visible'});
    await resumed.waitForFunction(()=>JSON.parse(localStorage.getItem('tac9.christmasGift.2026.round2.pick')).phase==='presented');
    await resumed.close();
    console.log('PASS .2 interrupted and offline pick recovery, keyboard/manual retry, same choice across requests, presentation acknowledgement after visibility, returning seen/claimed behavior; verified Home button across discount/winner reload, keyboard focus and no reroll; nine Home handoff / arrival paths including risk acceptance before and after Home, returning bell, authoritative ticket art, overlay fits three display sizes, personal code/copy, used status, wrong prefix, offline, prior cache and preview');
  } finally {await browser.close();}
})().catch(err=>{console.error(err);process.exitCode=1;});
