const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const localUi = path.resolve(__dirname, '../design-mockups/tac9-blender-ui-test');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : fs.existsSync(localUi) ? localUi : path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
const output = path.resolve(__dirname, '../test-artifacts/personal-progress-ui');
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
(async () => {
  fs.mkdirSync(output, { recursive:true });
  const browser = await chromium.launch({ headless:true, executablePath:'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe' });
  try {
    const page = await browser.newPage({ viewport:{ width:1600, height:1000 } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      window.testNativeMessages = [];
      Object.defineProperty(navigator, 'clipboard', { value:{writeText:async value => {window.copied=value;}} });
      window.chrome = window.chrome || {};
      window.chrome.webview = { postMessage:message => window.testNativeMessages.push(message), addEventListener:() => {} };
    });
    await page.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.origin !== 'http://tac9.test') return route.abort();
      const file = path.resolve(ui, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
      if (!file.startsWith(ui + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return route.fulfill({ status:404, body:'' });
      let body = fs.readFileSync(file);
      if (file === path.join(ui, 'index.html')) body = body.toString()
        .replace('const nativeRuntime = false;', 'const nativeRuntime = true;')
        .replace('<script type="module" src="./visual-preview.js"></script>', '')
        .replace('<link rel="stylesheet" href="./visual-preview.css">', '');
      return route.fulfill({ contentType:mime[path.extname(file)] || 'application/octet-stream', body });
    });
    await page.goto('http://tac9.test/');
    await page.waitForFunction(() => window.TaC9Workspace && window.TaC9Native);
    await page.addStyleTag({ content:'#bootSplash { display:none !important; }' });
    await page.evaluate(() => document.body.classList.remove('booting'));
    const deliver = message => page.evaluate(message => window.TaC9Native.receive(message), message);
    const label = selector => page.locator(selector).evaluate(el => el.dataset.tac9TitleValue || el.textContent);
    const event = (state, stepIndex, detail, percent = stepIndex * 10, stage = 'Applying settings', stepTotal = 10) => ({ type:'operation', value:percent, stageIndex:4, title:stage, message:detail, done:false, success:true, progressEvent:{ state, stepIndex, stepTotal, percent, stage, detail } });
    // Synthetic progress only. Use the same explicit choices as a confirmed Personal Settings run.
    const openApply = (valorant = true) => page.evaluate(yes => window.runPreviewOperation('windowsApplyPersonal', null, {
      valorant: yes, windowsVirtualizationOff: !yes, windowsSearch: 'Enable', xboxCompatible: false, confirmRecommendedMaintenance: false
    }), valorant);
    await openApply(false);
    await deliver({ type:'operation', value:90, stageIndex:4, title:'Request accepted', message:'Synthetic request', done:false, success:true });
    check(await page.locator('#operationStages > div').count() === 1, 'Personal Settings still shows fabricated five-phase completion.');
    check(await page.locator('#operationStages .done').count() === 0, 'A percentage marked a Personal Settings phase complete.');
    check(!(await label('#operationStages')).includes('Verified'), 'A request percentage was presented as verification.');
    check(await page.locator('#operationProgress').getAttribute('aria-valuenow') === '0', 'A gateway preamble invented Personal Settings progress.');

    const burst = [
      event('RUN', 1, 'Service: one'), event('OK', 1, 'Service one startup verified'),
      event('RUN', 2, 'Service: missing'), event('SKIP', 2, 'Not installed: missing'),
      event('RUN', 3, 'Setting: three'), event('WARN', 3, 'Setting three needs attention'),
      event('RUN', 4, 'Setting: four'), event('OK', 4, 'Setting four verified'),
      event('RUN', 5, '<img src=x onerror="window.unexpectedExecution=true">'), event('OK', 5, 'Setting five verified')
    ];
    await page.evaluate(messages => messages.forEach(message => window.TaC9Native.receive(message)), burst);
    const rows = await page.locator('#operationLog [data-personal-state]').evaluateAll(lines => lines.map(line => ({ state:line.dataset.personalState, step:Number(line.dataset.stepIndex), tone:line.dataset.tone, text:line.querySelector('.operation-log-message').textContent })));
    assert.deepEqual(rows.map(row => row.state), burst.map(message => message.progressEvent.state)); checks++;
    assert.deepEqual(rows.map(row => row.step), burst.map(message => message.progressEvent.stepIndex)); checks++;
    check(rows.filter(row => row.state === 'RUN').every(row => row.tone === 'run'), 'A later event falsely completed an earlier RUN row.');
    check(rows.find(row => row.state === 'SKIP').tone === 'skip', 'A skipped step became a completed step.');
    check(rows.find(row => row.state === 'WARN').tone === 'warn', 'A warning became a completed step.');
    check(await page.locator('#operationLog img').count() === 0 && !await page.evaluate(() => window.unexpectedExecution), 'Worker output was interpreted as HTML.');
    check(await page.locator('#operationStages .done').count() === 0, 'Settings event count fabricated phase verification.');

    const beforeTools = await page.locator('#operationProgress').getAttribute('aria-valuenow');
    await deliver(event('IMAGE_PROGRESS', 80, 'DISM RestoreHealth live progress: 80.0% reported by Windows.', 80, 'Windows servicing', 100));
    check(await page.locator('#operationProgress').getAttribute('aria-valuenow') === beforeTools, 'DISM percentage overwrote overall settings progress.');
    await deliver(event('IMAGE_PROGRESS', 0, 'SFC /scannow is starting. Waiting for verification progress...', 0, 'Windows servicing', 100));
    check(await page.locator('#operationProgress').getAttribute('aria-valuenow') === beforeTools, 'SFC starting reset overall settings progress.');
    check(await page.locator('#operationLog .operation-log-percent').allTextContents().then(values => values.includes('80.0%') && values.includes('0.0%')), 'Local DISM/SFC percentages were not preserved.');
    const dism = page.locator('#operationLog .operation-log-line').filter({ hasText:'DISM RestoreHealth' }).last();
    check(await dism.getAttribute('data-tone') === 'run', 'Starting SFC falsely completed DISM.');
    await deliver(event('IMAGE_RESULT', 100, 'DISM RESULT: CHECK LOGS - repair result unconfirmed.', 100, 'Windows repair result', 100));
    check(await page.locator('#operationLog [data-personal-state="IMAGE_RESULT"]').getAttribute('data-tone') === 'result', 'An unconfirmed repair verdict became verified success.');
    check(!(await label('#operationStages')).includes('Verified'), 'Tool percentages fabricated phase verification.');
    await deliver({ type:'operation', value:100, stageIndex:4, message:'Fixture worker finished with notes.', title:'Personal Settings finished', done:true, success:true });
    check(await label('#operationStages > div > span') === 'Finished with notes', 'A warning run lost its notes on final success.');
    check(await page.locator('#operationLog [data-personal-state="SKIP"]').getAttribute('data-tone') === 'skip', 'Final success overwrote a skipped step.');
    check(await page.locator('#operationLog [data-personal-state="WARN"]').getAttribute('data-tone') === 'warn', 'Final success overwrote a warning step.');
    check(await page.locator('#operationClose').isEnabled(), 'A finished Personal Settings operation cannot be closed.');
    await page.waitForTimeout(500);
    await page.screenshot({ path:path.join(output, 'personal-progress.png') });
    await page.locator('#operationClose').click();

    const maintenance = (name, state, percent, detail) => deliver({...event(state, 0, detail, percent, 'Recommended ' + name, 0),stageIndex:0});
    const progress = () => page.locator('#operationProgress').getAttribute('aria-valuenow');
    const finish = (success, warning, message) => deliver({type:'operation', value:100, stageIndex:4, done:true, success, warning, message, description:message, title:success ? 'Personal Settings applied' : 'Personal Settings needs attention'});
    const current = '#operationStages > div:first-child > span';
    const debloat = '#operationStages > div:nth-child(2)';
    const cleanup = '#operationStages > div:nth-child(3)';
    await openApply();
    await deliver(event('OK', 10, 'Windows verified.', 80));
    await maintenance('Debloat', 'RUN', 80, 'Checking installed apps.');
    await maintenance('Debloat', 'RUN', 86, 'Removing Calculator.');
    check(await progress() === '86' && await label(debloat+' > span') === 'Running', 'Debloat progress reaches the UI.');
    check(await label(cleanup+' > span') === 'Queued', 'Cleanup cannot appear complete when only Debloat started.');
    await maintenance('Debloat', 'OK', 90, 'Removed Calculator.');
    await maintenance('Cleanup', 'RUN', 96, 'Clearing selected browser caches.');
    check(await progress() === '96' && await label(debloat+' > span') === 'Finished' && await label(cleanup+' > span') === 'Running', 'Debloat outcome remains visible during Cleanup.');
    await maintenance('Cleanup', 'WARN', 99, 'One file is in use.');
    await finish(true, true, 'One file was kept.');
    check(await progress() === '100' && await label(current) === 'Finished with notes', 'Successful cleanup notes are preserved.');
    check(await label(cleanup+' > span') === 'Finished with notes', 'Cleanup notes remain attached to the correct stage.');
    check((await page.locator('#operationLog [data-tone="warn"]').allTextContents()).some(t => t.includes('Recommended Cleanup') && t.includes('One file is in use.')), 'Warning row names the affected stage.');
    await page.waitForFunction(() => document.querySelector('#operationProgressFill').getBoundingClientRect().width > document.querySelector('#operationProgress').clientWidth * .97);
    await page.screenshot({path:path.join(output,'maintenance-warning.png')});
    const natMessages = () => page.evaluate(() => window.testNativeMessages.map(m => typeof m === 'string' ? JSON.parse(m) : m).filter(m => m.action === 'mw4Nat'));
    check(await page.locator('#operationMw4Nat').isVisible(), 'Successful Apply did not offer MW4 NAT');
    await page.locator('#operationMw4Nat').click();
    check((await natMessages()).length === 0, 'Opening the panel ran a network operation');
    await page.screenshot({path:path.join(output,'mw4-nat.png')});
    const natButton = mode => page.locator('#mw4NatActions [data-nat="' + mode + '"]');
    await natButton('Repair').click();
    await page.locator('#mw4NatCancel').click();
    check((await natMessages()).length === 0, 'Cancel requested a repair');
    for (const mode of ['Check','Repair','Probe','Discovery','Undo']) {
      const before = (await natMessages()).length;
      await natButton(mode).click();
      if (mode !== 'Check') {
        check((await natMessages()).length === before, mode + ' skipped confirmation');
        await page.locator('#mw4NatConfirm').evaluate(button => {button.click();button.click();});
      }
      const runs = await natMessages(), request = runs.at(-1);
      check(runs.length === before+1 && request.mode === mode && request.confirmed === (mode !== 'Check') && /^[a-f0-9]{32}$/.test(request.id), 'Invalid Suite request for '+mode);
      await deliver({type:'mw4NatResult', id:'stale', success:true, message:'stale'});
      check(await page.locator('#mw4NatClose').isDisabled(), 'Unexpected reply released busy state');
      await deliver({type:'mw4NatResult',id:request.id,success:mode!=='Repair',message:mode+' <b>router</b>'});
      check(await page.locator('#mw4NatReport').textContent() === mode+' <b>router</b>', 'Output not rendered as plain text');
      if (mode==='Repair') check(await page.locator('#mw4NatStatus').textContent() === 'Needs attention', 'Failure reported as success');
    }
    const paths = [
      {label:'Router',address:'192.168.1.1',received:27,sent:27,medianMs:1,p95Ms:2,jitterMs:0.4,lossPercent:0},
      {label:'Internet',address:'1.1.1.1',received:26,sent:27,medianMs:18,p95Ms:39,jitterMs:3.1,lossPercent:3.7}
    ];
    const counters = {rxErrors:0,txErrors:0,rxDiscards:3,txDiscards:0,rxMbps:0.154,txMbps:0.022};
    await natButton('Check').click();
    const {id} = (await natMessages()).at(-1);
    await deliver({type:'networkSamplePhase',id,phase:'baseline'});
    check((await label('#mw4NatStatus')).includes('1.1.1.1'), 'Missing phase');
    await deliver({type:'mw4NatResult',id,success:true,message:'Check output',diagnostics:{
      paths,counters,nat:{source:'home adapter',discovery:'Reply',direct:'Reply',mappings:['Mapped here','Mapped here']},
      profile:{name:'Ethernet',note:'Last completed apply for this account. A dash means no recorded change.',
        rows:[['Receive side scaling','On',null],['IPv6 binding','Off','Off'],['IPv6 policy (system)','255','255'],['TcpAckFrequency','1','1'],['TCPNoDelay','Not set','1']].map(([name,current,applied])=>({name,current,applied}))}
    }});
    const results = page.locator('#networkResults');
    check(await results.locator('b').count()===0 && (await results.innerText()).includes('3.7%') && (await results.innerText()).includes('Differs'),'Missing results or unescaped network data');
    await page.screenshot({path:path.join(output,'network-diagnostics.png')});
    await natButton('Check').click();
    await deliver({type:'mw4NatResult',id:(await natMessages()).at(-1).id,success:true,message:'Incomplete',diagnostics:{
      nat:{source:'loopback',discovery:'Not tested',direct:'No reply',mappings:[],complete:false},profile:{name:'<b>unsafe</b>',rows:[]}
    }});
    check(await results.locator('b').count()===0 && await page.locator('#mw4NatReport').isVisible() && (await results.innerText()).includes('loopback'), 'Unsafe or missing partial result');
    const gateway={utc:'2026-12-22 18:34:21',pc:'192.168.1.169',gateway:'192.168.1.1',assignment:'DHCP',brand:'Calix',
      local:{ipv6:'Off',policy:'255',build:26300,bootMinutes:4},source:'home adapter',loopCache:false,discovery:'Reply',direct:'Reply',
      services:[{kind:'WANIPConnection:1',status:'Connected',wan:'Shared (possible CGNAT)',selected:true,mapping:'Missing',before:'Missing',
        attempts:['0'],faults:['AddPortMapping HTTP 500 / UPnP 501 (lease 0 s) : Action Failed'],conflictPossible:true}],
      mode:'Repair',mappings:['Missing'],complete:false};
    await natButton('Repair').click();
    await page.locator('#mw4NatConfirm').click();
    await deliver({type:'mw4NatResult',id:(await natMessages()).at(-1).id,success:false,message:'Simulated rejection. Private log marker.',diagnostics:{nat:gateway}});
    check((await label('#mw4NatStatus')).includes('501') && (await results.innerText()).includes('CGNAT'),'Missing 501 context');
    await page.locator('#natGuide summary').click();
    check((await label('#natGuideText')).includes('DHCP Reservation') && (await label('#natGuideText')).includes('192.168.1.169'),'Missing Calix instructions');
    await page.screenshot({path:path.join(output,'nat-router-rejection.png')});
    await page.setViewportSize({width:900,height:650});
    check(await page.locator('#mw4NatDialog').evaluate(d=>d.scrollWidth<=d.clientWidth+1),'NAT dialog overflow');
    await page.locator('#natFamily').selectOption({label:'Nokia'});
    check((await label('#natGuideText')).includes('Static IPv4'),'Router override not applied');
    await page.setViewportSize({width:1600,height:1000});
    await natButton('Watch').click();
    const watch=(await natMessages()).at(-1);
    check(watch.mode==='Watch' && !watch.confirmed && await page.locator('#mw4NatStop').isVisible(),'Watch must be read-only and cancellable');
    await deliver({type:'networkSamplePhase',id:watch.id,phase:'waiting'});
    check((await label('#mw4NatStatus')).includes('Start COD'),'Launch phase missing');
    await deliver({type:'mw4NatResult',id:watch.id,success:true,diagnostics:{
      before:{...gateway,mode:'Check',game:'Closed',services:[],complete:true},
      nat:{...gateway,mode:'Check',game:'COD owns UDP 3074',source:'loopback',services:[],complete:true}
    }});
    check((await results.innerText()).includes('COD owns UDP 3074'),'Second sample missing');
    await page.locator('#natEvidence summary').click();
    await page.locator('#natCopy').click();
    const copied=await page.evaluate(()=>window.copied);
    check(copied.includes('501') && copied.includes('Launch recheck') && !copied.includes('Private log marker'),'Report missing before/after evidence or copied private log');
    await page.locator('#natClear').click();
    check(!(await page.locator('#natEvidenceText').inputValue()),'Report was not cleared');
    const beforeLoad = (await natMessages()).length;
    check(await page.locator('#networkLoadNotice').isVisible() && (await label('#networkLoadNotice')).includes('several GB'), 'No bandwidth notice');
    await natButton('Load').evaluate(b=>{b.click();b.click();});
    const run = (await natMessages()).at(-1);
    check(run.mode==='Load' && run.confirmed && (await natMessages()).length===beforeLoad+1,'Duplicate or unconfirmed load test');
    check(await page.locator('#mw4NatReview').isHidden(), 'LibreSpeed required a second click');
    for (const [phase,expected] of [['baseline','Idle latency'],['selecting','Test server'],['ping','Test server'],['download','Download'],['upload','Upload']]) {
      await deliver({type:'networkSamplePhase',id:run.id,phase});
      check(await label('#networkLoadSteps [aria-current]')===expected, 'Incorrect '+phase+' phase');
    }
    await page.screenshot({path:path.join(output,'network-load-progress.png')});
    const speed = {server:'Test server',downloadMbps:923.17,uploadMbps:33.31,pingMs:14.54,jitterMs:1.56};
    await deliver({type:'mw4NatResult',id:run.id,success:true,message:'',diagnostics:{paths,counters,load:{
      speed,counters:null,paths:[{label:'Cloudflare',download:{samples:12,peakMbps:81,medianMs:53,addedMs:35},upload:{samples:0,reason:'Not enough sustained traffic.'}}]
    }}});
    const loadText = await results.innerText();
    check(['923.17 Mbps','33.31 Mbps','+35 ms','Inconclusive','Counters unavailable'].every(t=>loadText.includes(t)), 'Misleading load result');
    check(await page.locator('#networkLoadSteps').isHidden(), 'Progress left visible after transfer');
    await natButton('Load').click();
    const repeat = (await natMessages()).at(-1);
    const idlePaths = [paths[0],{...paths[1],label:'Cloudflare'},{...paths[1],label:'Google',address:'8.8.8.8',medianMs:15}];
    await deliver({type:'mw4NatResult',id:repeat.id,success:true,message:'',diagnostics:{paths:idlePaths,counters,load:{
      speed,counters:{...counters,rxDiscards:0,rxMbps:315.34,txMbps:12.2},
      paths:[{label:'Router',download:{samples:24,medianMs:1,p95Ms:1,jitterMs:0.2,lossPercent:0,addedMs:0},
        upload:{samples:21,medianMs:1,p95Ms:1,jitterMs:0.3,lossPercent:0,addedMs:0}},
        {label:'Cloudflare',download:{samples:24,medianMs:25,p95Ms:31,jitterMs:3.5,lossPercent:0,addedMs:7},
        upload:{samples:21,medianMs:19,p95Ms:23,jitterMs:2.1,lossPercent:0,addedMs:1}},
        {label:'Google',download:{samples:24,medianMs:26,p95Ms:32,jitterMs:3.6,lossPercent:0,addedMs:11},
        upload:{samples:21,medianMs:14,p95Ms:17,jitterMs:1.2,lossPercent:0,addedMs:-1}}]
    }}});
    check(await results.locator('table').nth(1).locator('tbody tr').count()===6,'Missing loaded target or transfer');
    await page.screenshot({path:path.join(output,'network-load.png')});
    await natButton('Load').click();
    const stopped = (await natMessages()).at(-1);
    await page.locator('#mw4NatStop').click();
    check(await page.evaluate(id=>testNativeMessages.map(m=>typeof m==='string'?JSON.parse(m):m).some(m=>m.action==='cancelNetworkSample' && m.id===id),stopped.id),'Missing stop request');
    await deliver({type:'mw4NatResult',id:stopped.id,success:false,cancelled:true,message:'Sampling stopped.'});
    check(await results.isHidden() && await page.locator('#mw4NatReport').isVisible(),'Stale load results');
    await page.locator('#mw4NatClose').click();
    await page.locator('#operationClose').click();

    await openApply();
    check(await page.locator('#operationMw4Nat').isHidden(), 'NAT action visible during Apply');
    check(await page.locator('#operationStages [data-maintenance-state]').count() === 0, 'Previous stage outcomes were not cleared.');
    await deliver(event('ERROR', 2, 'Windows stopped before verification.', 16));
    await maintenance('Debloat', 'SKIP', 80, 'Windows could not be verified.');
    await maintenance('Cleanup', 'SKIP', 90, 'Windows could not be verified.');
    await finish(false, false, 'Windows did not return a verified result.');
    check(await progress() === '16' && await label(current) === 'Stopped', 'Skipped stages must not advance the bar.');
    check(await page.locator('#operationStages [data-maintenance-state="SKIP"]').count() === 2 && await page.locator('#operationLog [data-tone="skip"]').count() === 2, 'Both skipped stages need distinct log entries and statuses.');
    await page.locator('#operationClose').click();

    await openApply();
    await maintenance('Debloat', 'ERROR', 90, 'One app could not be removed.');
    await maintenance('Cleanup', 'RUN', 92, 'Scanning cleanup locations.');
    await maintenance('Cleanup', 'OK', 99, 'Two files removed.');
    await page.setViewportSize({width:1024,height:600});
    const apps = Array.from({length:32}, (_,i) => 'Microsoft.LongAppName.PackageNumber' + i).join(', ');
    await finish(false, false, 'Apps still present or unverified. ' + apps + '. Recommended Cleanup finished.');
    check(await progress() === '99' && await label(debloat+' > span') === 'Needs attention' && await label(cleanup+' > span') === 'Finished', 'Partial Debloat cannot erase a successful Cleanup result.');
    check(await label(current) === 'Needs attention' && (await page.locator('#operationLog').textContent()).includes(apps), 'A completed partial run must retain the full failure list.');
    check(await page.locator('#operationLog').evaluate(el => el.getBoundingClientRect().bottom <= el.parentElement.getBoundingClientRect().bottom + 1), 'Long package lists pushed the progress log out of view.');
    check(await page.locator('#operationClose').evaluate(el => el.getBoundingClientRect().bottom <= innerHeight), 'Long package lists hid the Close button.');
    await page.screenshot({path:path.join(output,'maintenance-partial.png')});
    await page.setViewportSize({width:1600,height:1000});
    check(await page.locator('#operationStages .done').count() === 1, 'Partial failure marked an unverified step complete.');
    await page.locator('#operationClose').click();

    await openApply();
    await maintenance('Debloat', 'OK', 90, 'No eligible apps were installed.');
    await maintenance('Cleanup', 'OK', 99, 'No eligible files were found.');
    await finish(true, true, 'Windows finished with notes.');
    check(await label(current) === 'Finished with notes' && await page.locator('#operationStages .done').count() === 2, 'Final native warning was lost in a run without a prior WARN event.');
    await page.locator('#operationClose').click();

    await page.evaluate(() => window.runPreviewOperation('windowsRestorePersonal'));
    await deliver({ type:'operation', value:80, stageIndex:4, message:'Legacy restore snapshot', title:'Restoring settings', done:false, success:true });
    check(await page.locator('#operationStages > div').count() === 1 && await page.locator('#operationStages .done').count() === 0, 'Legacy restore snapshots fabricated phase completion.');
    check(await page.locator('#operationLog .operation-log-line').last().getAttribute('data-tone') === 'info', 'Legacy snapshot was called verified without an outcome.');
    await deliver({ type:'operation', value:100, message:'Restore fixture finished.', done:true, success:true });
    check(await page.locator('#operationMw4Nat').isHidden(), 'Restore exposed an unrelated NAT action');
    check(await label('#operationStages > div > span') === 'Finished', 'Warning state leaked into the next operation.');
    await page.locator('#operationClose').click();
    await page.evaluate(() => window.runPreviewOperation('gpu'));
    check(await page.locator('#operationStages > div').count() === 5, 'An unrelated operation lost its stage UI.');
    check(errors.length === 0, 'Browser errors: ' + errors.join('; '));
    const result = { passed:true, checks, actualBrowserUi:true, nativeBridgeMocked:true, burstOrderPreserved:true, windowsSettingsChanged:false, dismOrSfcExecuted:false };
    fs.writeFileSync(path.join(output, 'results.json'), JSON.stringify(result, null, 2));
    console.log(JSON.stringify(result));
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
