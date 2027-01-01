const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const project = path.resolve(__dirname, '..');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(project, '../../design-mockups/tac9-blender-ui-test');
const output = process.env.TAC9_CAPTURE_PATH || path.join(project,'test-artifacts/optimization-guide');
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
async function testMaintenanceDecisions({page, check, deliver, load, messages, capture, choice, data}) {
  const dialog = page.locator('#personalMaintenanceDialog');
  const decisions = async () => (await messages()).filter(m=>m.action==='personalMaintenanceDecision');
  const prompt = {type:'personalMaintenancePrompt',requestId:'a'.repeat(32),xboxCompatible:false,windowsOk:true};
  await deliver(prompt);
  check(!await dialog.count(), 'Only an active apply can open the follow-up');
  let id=0;
  for (const action of ['both','debloat','cleanup','neither','escape','skip','timeout']) {
    const xbox = action==='cleanup';
    const debloat = ['both','debloat'].includes(action), cleanup = ['both','cleanup'].includes(action);
    const before = (await decisions()).length;
    await choice('reviewedPersonalSearch','Enable').check();
    await choice('personalValorant','yes').check();
    await choice('personalXbox',xbox?'yes':'no').check();
    await page.locator('#personalApply').click();
    await page.locator('#confirmAccept').click();
    const requestId=String(++id).padStart(32,'0');
    const partial = action==='debloat';
    const checkpointWarning = action==='both' || action==='cleanup';
    const windowsMessage = checkpointWarning ? 'No new Windows restore point confirmed. Continuing with the verified TaC9 settings backup.' : partial ? 'Fixture issue in Windows' : 'Windows settings finished.';
    await deliver({...prompt,requestId,xboxCompatible:xbox,windowsOk:!partial,windowsMessage});
    check((await dialog.innerText()).includes('No new Windows restore point confirmed.') === checkpointWarning, 'Optional restore point status is accurate '+action);
    check(await dialog.evaluate(e=>e.matches(':modal')) && !await dialog.locator('input:checked').count(),'Follow-up modal has no defaults');
    if (partial) check((await dialog.innerText()).includes('Fixture issue'), 'Partial Windows errors remain visible');
    check((await dialog.innerText()).includes('Permanently delete')===!xbox && (await dialog.innerText()).includes('Keep shared caches')===xbox,'Cleanup scope follows Xbox');
    if (action==='both') {
      await capture('optional');
      await page.evaluate(() => document.documentElement.dataset.tac9Theme='classic');
      await capture('optional-classic');
    }
    const button=dialog.locator('#personalRunSelected');
    check(await button.isDisabled(),'No default permission');
    await choice('personalDebloat',debloat?'yes':'no').check();
    check(await button.isDisabled(),'Both decisions required');
    await choice('personalCleanup',cleanup?'yes':'no').check();
    check(await button.isEnabled() && (await decisions()).length === before, 'Both answers and a click needed');
    if (xbox) {
      await page.setViewportSize({width:1024,height:600});
      await capture('cleanup-only');
      check(await dialog.evaluate(e=>e.scrollWidth <= e.clientWidth+1), 'Dialog fits small window');
    }
    if (action==='escape') await page.keyboard.press('Escape');
    else if (action==='skip') await dialog.locator('#personalSkipBoth').click();
    else if (action!=='timeout') await button.click();
    if (action!=='timeout') {
      check(!await dialog.count() && (await decisions()).length===before+1,'Exactly one response');
      assert.deepEqual((await decisions()).at(-1),{action:'personalMaintenanceDecision',requestId,debloat,cleanup});
    }
    for (const [stage, selected] of [['Recommended Debloat',debloat],['Recommended Cleanup',cleanup]]) {
      await deliver({type:'operation',done:false,success:true,message:stage,value:90,progressEvent:{state:selected?'OK':'DECLINED',stage,stepIndex:0,stepTotal:0}});
    }
    await deliver({type:'operation',done:true,success:!partial,value:100,message:'Completed'});
    check(!await dialog.count(), 'The completion message closes stale prompts');
    if (action==='timeout') check((await decisions()).length===before,'No response grants no permission');
    const stages=await page.locator('#operationStages .operation-stage > span').evaluateAll(rows=>rows.map(el=>el.dataset.tac9TitleValue || el.textContent));
    check(stages[1]===(debloat?'Finished':'Not selected') && stages[2]===(cleanup?'Finished':'Not selected'),'Activity matches selected stages '+action+' '+JSON.stringify(stages));
    await deliver({type:'operationResult',key:'windowsApplyPersonal',success:!partial,data:{windowsCompleted:true},message:'Fixture finished'});
    await load('windowsPersonal',data);
    await page.locator('#operationClose').click();
    if(await page.locator('#resultToastClose').isVisible()) await page.locator('#resultToastClose').click();
    await page.setViewportSize({width:1600,height:1000});
  }
}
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
    await page.goto('http://tac9.test/?view=suite');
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
    const mode = {type:'mode', view:'suite', version:'13.0.31.4', runtimeVersion:'13.0.31.4', startupRiskRequired:true};
    const risk = page.locator('#startupRiskDialog');
    const consent = page.locator('#startupRiskConfirm');
    const proceed = page.locator('#startupRiskContinue');
    await deliver(mode);
    check(!await risk.isVisible(), 'Keep notice behind the opening movie');
    await page.evaluate(()=>{
      document.getElementById('bootSplash')?.remove();
      window.dispatchEvent(new Event('tac9-startup-complete'));
    });
    await risk.waitFor();
    await capture('start-notice');
    check(await risk.evaluate(el=>el.matches(':modal')), 'Startup notice blocks underlying controls');
    check(!await consent.isChecked() && await proceed.isDisabled(), 'Consent starts unchecked and Continue is disabled');
    await page.keyboard.press('Escape');
    await deliver({type:'startupRiskAccepted',success:true});
    check(await risk.isVisible() && await proceed.isDisabled(), 'Neither Escape nor a stale receipt dismisses the notice');
    await consent.check();
    check(await proceed.isEnabled() && await risk.isVisible(), 'Consent alone does not open the Suite');
    await consent.uncheck();
    check(await proceed.isDisabled(), 'Unchecking disables Continue');
    await consent.check();
    await proceed.click();
    check((await messages()).some(m=>m.action==='acceptStartupRisk' && m.confirmed===true), 'Submit to native gate');
    check(await risk.isVisible() && await proceed.isDisabled(), 'Keep dialog open until native acceptance');
    await deliver({type:'startupRiskAccepted',success:false,message:'Please retry'});
    check(await risk.isVisible() && await proceed.isEnabled() && await page.locator('#startupRiskError').innerText()==='Please retry', 'Rejected acceptance is recoverable');
    await proceed.click();
    await deliver({type:'startupRiskAccepted',success:true});
    await deliver(mode);
    check(!await risk.isVisible() && !await page.locator('body[data-risk-pending]').count(), 'One acceptance this launch');
    const group = '.op-tool-group';
    const row = '.optimization-command-entry';
    const search = page.locator('#findOptimizationTool');
    await search.waitFor();
    await capture('tools');
    check(await count(group) === 5 && await count(row) === 12, 'Five categories and twelve tools');
    for (const [term, groups, rows] of [['ReCyClE BiN',1,1],['desktop & startup',1,2],['xbox',2,2],['nothingzz',0,0],[' ',5,12]]) {
      await search.fill(term);
      const match = [await count(group), await count(row)];
      check(match[0] === groups && match[1] === rows, term+' returned '+match);
      check(await page.locator('#noOptimizationResults').isVisible() === (rows === 0), 'Empty state for '+term);
    }
    await search.fill('preset');
    await page.locator('[data-workspace="personal"]').first().click();
    const data = {windowsSearch:'Disable', windowsSearchState:'Stopped · Disabled', backupAvailable:true, valorant:false, xboxCompatible:false};
    await load('windowsPersonal',data);
    await capture('personal');
    const choice = (name,value) => page.locator('input[name="'+name+'"][value="'+value+'"]');
    const bar = page.locator('#personalWhatThisDoes > summary');
    check(await count('#planChoices .plan-question') === 3 && await count('#planChoices input:checked')===0, 'Just three unanswered questions');
    check(await page.locator('#personalApply').isDisabled() && await bar.isVisible() && !await page.locator('#personalRecallNotice').isVisible(), 'Review collapsed, Apply disabled');
    check(await page.locator('.plan-question-title').evaluateAll(list => list.length===3 && list.every(el=>el.innerText.trim().length>8 && el.getBoundingClientRect().height >= 16)), 'All question labels are readable');
    check(await page.locator('#planChoices .plan-answers').evaluateAll(list => new Set(list.map(el=>el.getBoundingClientRect().right)).size===1), 'Yes and No aligned across all questions');
    await choice('reviewedPersonalSearch','Enable').check();
    await choice('personalValorant','yes').check();
    await choice('personalXbox','no').check();
    await capture('answered');
    await bar.click();
    await capture('review');
    await page.locator('#planFiles').scrollIntoViewIfNeeded();
    await capture('maintenance');
    check(await page.locator('.plan-maintenance .tac9-title-svg').evaluateAll(list => list.length===2 && list.every(el=>el.getBoundingClientRect().height >= 12 && el.getBoundingClientRect().width > 60)), 'Both maintenance source captions are full size');
    const network = page.locator('[data-section="network"]');
    await network.locator('summary').click();
    check((await network.innerText()).includes('Disable IPv6'), 'Xbox off explains IPv6 effect');
    await choice('personalXbox','yes').check();
    check((await network.innerText()).includes('Keep your current adapter'), 'Xbox protection updates network details');
    check((await page.locator('#planCleanup').innerText()).includes('Preserve shared caches'), 'Xbox protection changes Cleanup');
    await load('windowsPersonal',data);
    check(await network.evaluate(e => e.open), 'Keep open topics on a new status update');
    check(await choice('personalXbox','yes').isChecked(), 'Keep unsaved protection choice');
    await page.locator('#planExpand').click();
    check(await count('#planTopics details[open]') === 8,'All topics open');
    await page.locator('#planExpand').click();
    check(await count('#planTopics details[open]') === 0,'All topics close');
    await bar.click();
    for (const width of [1280, 1024, 768, 390]) {
      await page.setViewportSize({width, height:width===390 ? 844 : 720});
      await page.waitForTimeout(190);
      check(!await page.locator('#workspaceBody,#personalPlan,.plan-choices .plan-question,.plan-answers,.plan-topic summary,.plan-maintenance section').evaluateAll(rows => rows.some(r=> r.scrollWidth>r.clientWidth+2)), 'Personal content fits at '+width);
      if (width === 1280) {
        await page.locator('#workspaceBody').evaluate(e=>e.scrollTop=0);
        await capture('personal-xbox');
        await page.locator('#personalApply').click();
        await capture('confirm');
        check(await page.locator('#confirmAccept').evaluate(el=>el.getBoundingClientRect().bottom <= innerHeight), 'Apply confirmation fits');
        await page.locator('#confirmCancel').click();
      }
    }
    check(!(await messages()).some(m=>m.action==='run'), 'No operations dispatched while browsing or canceling');
    await page.setViewportSize({width:1600,height:1000});
    await testMaintenanceDecisions({page, check, deliver, load, messages, capture, choice, data});
    await deliver({type:'operationResult',key:'windowsApplyPersonal',success:false,message:'Stopped before applying settings.',data:{completed:false,restorePointFailed:true,maintenanceAllowed:false}});
    await load('windowsPersonal',data);
    check(await page.locator('#planProtection').evaluate(el=>el.open && el.innerText.includes('Turn on system protection') && el.innerText.includes('Configure')), 'Restore point failure reveals recovery steps across refresh');
    await page.locator('#planProtection').scrollIntoViewIfNeeded();
    await page.locator('#resultToastClose:visible').count().then(async n=>{if(n) await page.locator('#resultToastClose').click()});
    await capture('system-protection');
    await page.locator('#workspaceBack').click();
    await search.fill('');
    await page.evaluate(() => document.documentElement.dataset.tac9Theme='classic');
    await capture('tools-classic');
    await page.reload();
    await page.waitForFunction(() => window.TaC9Native);
    await page.evaluate(()=>{document.getElementById('bootSplash')?.remove(); document.body.classList.remove('booting');});
    await deliver(mode);
    await risk.waitFor();
    check(!await consent.isChecked() && await proceed.isDisabled(), 'Next launch must confirm again');
    await page.setViewportSize({width:1024,height:600});
    await page.locator('#startupRiskExit').click();
    check((await messages()).some(m=>m.action==='window' && m.command==='close') && !(await messages()).some(m=>m.action==='acceptStartupRisk'), 'Exit without consent');
    check(!errors.length,errors.join('; '));
    console.log('PASS '+checks+' optimization guide checks');
  } finally { await browser.close(); }
})().catch(error=>{ console.error(error); process.exitCode=1; });
