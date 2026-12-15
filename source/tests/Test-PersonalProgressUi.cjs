const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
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
    await page.evaluate(() => window.runPreviewOperation('windowsApplyPersonal'));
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
    const openApply = () => page.evaluate(() => window.runPreviewOperation('windowsApplyPersonal', null, {confirmRecommendedMaintenance:true}));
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
    await page.locator('#operationClose').click();

    await openApply();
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
