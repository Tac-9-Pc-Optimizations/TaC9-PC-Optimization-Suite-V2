const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const project = path.resolve(__dirname, '..');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(project, '../../design-mockups/tac9-blender-ui-test');
const output = process.env.TAC9_CAPTURE_PATH || path.join(project,'test-artifacts/repair-compatibility');
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
(async () => {
  fs.mkdirSync(output, { recursive:true });
  const browser = await chromium.launch({ headless:true, executablePath:process.env.TAC9_BROWSER_PATH || 'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe' });
  try {
    const page = await browser.newPage({ viewport:{ width:1600, height:1000 } });
    page.setDefaultTimeout(7000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      localStorage.setItem('tac9.suite.appearance.v1','christmas');
      window.testMessages = [];
      const receivers = [];
      window.chrome = window.chrome || {};
      window.chrome.webview = { postMessage:message => window.testMessages.push(typeof message === 'string' ? JSON.parse(message) : message), addEventListener:(name, fn) => { if (name === 'message') receivers.push(fn); } };
      window.testDeliver = message => receivers.forEach(fn => fn({ data:message }));
    });
    await page.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.origin !== 'http://tac9.test') return route.abort();
      const file = path.resolve(ui, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
      if (!file.startsWith(ui + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return route.fulfill({ status:404, body:'' });
      let body = fs.readFileSync(file);
      if (file === path.join(ui, 'index.html')) body = body.toString().replace('const nativeRuntime = false;', 'const nativeRuntime = true;').replace('<script type="module" src="./visual-preview.js"></script>', '').replace('<link rel="stylesheet" href="./visual-preview.css">', '');
      return route.fulfill({ contentType:mime[path.extname(file)] || 'application/octet-stream', body });
    });
    await page.goto('http://tac9.test/?view=repair');
    await page.waitForFunction(() => window.TaC9Workspace && window.TaC9Native);
    await page.addStyleTag({ content:'#bootSplash {display:none !important;}' });
    await page.evaluate(() => document.body.classList.remove('booting'));
    const deliver = message => page.evaluate(message => window.testDeliver(message), message);
    const load = (key,data) => deliver({type:'query',key,success:true,data});
    const messages = () => page.evaluate(() => window.testMessages);
    const capture = async name => {
      await page.evaluate(() => document.fonts.ready);
      await page.waitForTimeout(350);
      await page.screenshot({path:path.join(output,name+'.png')});
    };
    const count = selector => page.locator(selector + ':visible').count();
    const mode = {type:'mode', view:'suite', version:'13.0.31.6', runtimeVersion:'13.0.31.6', startupRiskRequired:true};
    const risk = page.locator('#startupRiskDialog');
    const consent = page.locator('#startupRiskConfirm');
    const proceed = page.locator('#startupRiskContinue');
    await deliver({...mode,repairMode:'tac9'});
    check(!await risk.isVisible(), 'Keep notice behind the opening movie');
    await page.evaluate(()=>{
      document.getElementById('bootSplash')?.remove();
      window.dispatchEvent(new Event('tac9-startup-complete'));
    });

    await risk.waitFor();
    await consent.check(); await proceed.click();
    await deliver({type:'startupRiskAccepted',success:true});
    await page.locator('.nav-button[data-view="repair"]').click();
    const click = selector => page.locator(selector).click();
    const visible = selector => page.locator(selector).isVisible();
    const runs = async () => (await messages()).filter(m => m.action==='run');
    const last = async () => (await runs()).at(-1);
    const finish = async key => {
      await deliver({type:'operation',value:100,stage:4,done:true,success:true,title:'Check complete',message:'Verified by the test fixture.'});
      await deliver({type:'operationResult',key,success:true,message:'Verified by the test fixture.'});
      if (await visible('#operationClose')) await click('#operationClose');
    };
    const accept = page.locator('#confirmAccept');
    for (const repairMode of ['tac9','standard','unknown',undefined]) {
      const safe=repairMode!=='standard';
      await deliver({...mode,repairMode});
      check(await visible(safe ? '#repairDiagnostics' : '#repairChanges'), 'Correct default page for '+repairMode);
      check((await page.locator('[data-screen=repair]').getAttribute('data-repair-mode'))===(repairMode||'unknown'),'Host mode');
      check((await page.locator('#repairFullHint').textContent()).includes('Recommended')===!safe,'Custom modes never recommend repair');
      if (repairMode) await capture('repair-'+repairMode);
      if (repairMode==='tac9') {
        for (const [width,height] of [[1280,720],[1024,680],[860,600]]) {
          await page.setViewportSize({width,height});
          await capture('repair-'+width);
          const fit=await page.locator('.repair-layout').evaluate(el=>el.scrollWidth-el.clientWidth);
          check(fit<=2,'Repair page overflows at '+width+' by '+fit);
          check(await page.evaluate(()=>document.querySelector('.repair-side').getBoundingClientRect().top>=document.querySelector('.repair-main .progress-panel').getBoundingClientRect().bottom), 'Session must not cover diagnostic controls at '+width);
          await click('[data-confirm-operation="sfcVerify"]');
          await click('#confirmCancel');
          await page.locator('.repair-layout').evaluate(el=>el.scrollTop=0);
        }
        await page.setViewportSize({width:1600,height:1000});
      }
      await click('[data-repair-page=diagnostics]');
      for (const key of ['dismCheck','dismScan','sfcVerify']) {
        const before=(await runs()).length;
        await click('[data-confirm-operation="'+key+'"]');
        check((await page.locator('#confirmMessage').innerText()).includes('No repair will run.'),'Read-only explanation');
        check(!await visible('#repairRiskCheck') && await accept.isEnabled(), 'No servicing checkbox for a check');
        await accept.click();
        check((await runs()).length===before+1 && (await last()).key===key && !(await last()).payload.confirmCustomServicing,'Diagnostic only');
        await finish(key);
        check((await page.locator('#repairStateBadge').textContent()).includes('Check complete'),'Check result stays on page');
      }
      await click('[data-repair-page=repairs]');
      for(const key of ['repairFull','dism','sfc']){
        const before=(await runs()).length;
        await click('[data-confirm-operation="'+key+'"]');
        check(await visible('#repairRiskWarning')===safe && await accept.isDisabled()===safe,'Confirmation '+repairMode+' '+key);
        if(safe){
          if (key==='repairFull' && repairMode==='tac9') await capture('custom-repair-confirmation');
          await page.locator('#repairRiskCheck').check();
          check(await accept.isEnabled(),'Explicit opt-in');
          await click('#confirmCancel');
          check((await runs()).length===before,'Cancel sends nothing');
          await click('[data-confirm-operation="'+key+'"]');
          check(await accept.isDisabled(),'Fresh acknowledgment required');
          await page.locator('#repairRiskCheck').check();
        }
        await accept.click();
        check((await runs()).length===before+1 && (await last()).key===key && !!(await last()).payload.confirmCustomServicing===safe,'Verified request '+key);
        await finish(key);
      }
    }
    await deliver({...mode,repairMode:'tac9'});
    for (const key of ['openSystemProtection','openSystemRestore']) {
      await click('[data-recovery="'+key+'"]');
      check((await last()).key===key,'Recovery button '+key);
    }
    await click('.nav-button[data-view="cleanup"]');
    for(const repairMode of ['tac9','standard','unknown']){
      await deliver({...mode,repairMode});
      await click('#cleanupScan');
      const row={id:'component-cleanup',label:'Windows component cleanup (DISM)',group:'deep',description:'Windows servicing cleanup.',available:true,selectedByDefault:true,fileCount:0,bytes:0,estimateKnown:false,paths:[],confirmKind:'deep'};
      await load('windowsCleanupScan',{scanId:'ui-fixture-scan',categories:[row]});
      const option=page.locator('[data-cleanup-id="component-cleanup"]');
      check(!await option.isChecked(),'Never preselect servicing');
      if (!await option.isVisible()) await page.locator('details.cleanup-optional').filter({has:option}).locator(':scope > summary').click();
      await option.check(); await click('#cleanupClean');
      const safe=repairMode!=='standard';
      check(await page.locator('#cleanupConfirmAccept').isDisabled()===safe,'Deep cleanup consent');
      if (safe) { await page.locator('#cleanupRepairRiskCheck').check(); }
      await click('#cleanupConfirmAccept');
      const operation=await last();
      check(operation.key==='windowsCleanupSelected' && !!operation.payload.confirmCustomServicing===safe && operation.payload.confirmDeepCleanup,'Deep cleanup acknowledgment payload');
      await finish(operation.key);
    }
    check(errors.length===0,errors.join('; '));
    console.log('PASS '+checks+' Windows Repair interface checks with simulated requests. No live servicing.');
  }finally{await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
