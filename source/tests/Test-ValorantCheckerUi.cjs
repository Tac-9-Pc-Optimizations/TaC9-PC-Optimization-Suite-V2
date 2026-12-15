const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const project = path.resolve(__dirname, '..');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(project, '../../design-mockups/tac9-blender-ui-test');
const output = path.resolve(process.env.TAC9_UI_TEST_OUTPUT || path.join(project, 'test-artifacts/valorant-checker-ui'));
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
const fixtureLabels = { Pass:'Enabled and verified', NeedsFix:'Not enabled', RestartRequired:'Requested; not running yet', BiosRequired:'Disabled in firmware', Missing:'Not installed', Unknown:'Windows could not confirm', Info:'Informational check only', Unsupported:'Not supported on this PC' };
const row = (id, status, fixable=false, detail='Fixture status.') => ({ id, label:id, value:'Fixture value', stateLabel:fixtureLabels[status] || 'Unconfirmed state', nextStep:'Next step for ' + id, status, fixable, detail, category:'Windows requirement' });
const report = (rows, extra={}) => ({ schema:1, checkedAt:'2026-09-21T12:00:00Z', summary:'Windows checks completed. Review the listed results.', rows, backupAvailable:false, restartRequired:false, gameLaunchVerified:false, ...extra });

(async () => {
  fs.mkdirSync(output, { recursive:true });
  const browser = await chromium.launch({ headless:true, executablePath:process.env.TAC9_BROWSER_PATH || 'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe' });
  try {
    const page = await browser.newPage({ viewport:{ width:1600, height:1000 } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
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
    const load = data => deliver({ type:'query', key:'windowsValorantCheck', success:true, data });
    const messages = () => page.evaluate(() => window.testMessages);
    const runs = async () => (await messages()).filter(message => message.action === 'run');
    const queries = async () => (await messages()).filter(message => message.action === 'query' && message.key === 'windowsValorantCheck');
    const checkBody = () => page.locator('#workspaceBody').innerText();
    const finish = async (key, success, data) => {
      await deliver({ type:'operation', key, done:true, success, value:100, title:'Fixture finished', description:'Mocked operation only.' });
      await deliver({ type:'operationResult', key, success, message:data.message, data });
      await page.locator('#operationClose').click();
      await page.locator('#resultToastClose').click();
    };
    check(await page.locator('[data-workspace="valorant-checker"]').count() === 2, 'Checker is available in command center and Windows Repair');
    await page.locator('[data-workspace="valorant-checker"]').first().click();
    check((await queries()).length === 1 && (await runs()).length === 0, 'Opening checker only requests read-only state');
    check(await page.locator('#valorantCheck').isDisabled() && await page.locator('#valorantRepair').isDisabled() && await page.locator('#valorantRestore').isDisabled(), 'No mutations are available during initial check');
    check((await checkBody()).includes('No settings are being changed'), 'Initial check explains that it is read only');
    await deliver({ type:'query', key:'windowsValorantCheck', success:false, message:'Windows status fixture unavailable.' });
    check(await page.locator('#valorantCheck').isEnabled() && await page.locator('#valorantRepair').isDisabled(), 'Failed first check permits retry but no repair');
    check(await page.locator('#valorantCheckError').isVisible(), 'Query failure remains visible');
    await page.locator('#valorantCheck').click();
    await load(report([
      row('Secure Boot', 'BiosRequired'), row('TPM 2.0', 'Pass'), row('VBS', 'NeedsFix', true),
      row('Memory Integrity', 'RestartRequired'), row('Vanguard', 'Missing'), row('IOMMU', 'Unknown'),
      row('On-demand mode', 'Info'), row('Windows support', 'Unsupported')
    ]));
    const labels = { Pass:'Verified', NeedsFix:'Needs fixing', RestartRequired:'Restart required', BiosRequired:'BIOS change needed', Missing:'Missing', Unknown:'Could not verify', Info:'Information', Unsupported:'Not supported' };
    for (const [status, label] of Object.entries(labels)) check((await page.locator(`[data-valorant-status="${status}"]`).innerText()).includes(label), status + ' has a clear status label');
    for (const [status, stateLabel] of Object.entries(fixtureLabels)) {
      const item=page.locator(`[data-valorant-status="${status}"]`);
      check(await item.locator('[data-valorant-current]').innerText() === stateLabel, status + ' renders explicit evidence-backed current state');
      check((await item.locator('[data-valorant-next]').innerText()).startsWith('Next step for '), status + ' renders its specific next instruction');
      check(await item.locator('dt').allTextContents().then(values => values.join('|')) === 'Current state|What to do', status + ' separates current state from action');
      check(await item.locator('[data-valorant-verified="true"]').count() === (status === 'Pass' ? 1 : 0), status + ' only a verified Pass receives a checkmark');
    }
    for (const [key,count] of Object.entries({ready:1,attention:5,unconfirmed:1,info:1})) check(await page.locator(`[data-valorant-count="${key}"] b`).textContent() === String(count), key + ' count reflects evidence states');
    check(await page.locator('#valorantCheckRows input[type="checkbox"], #valorantCheckRows [role="checkbox"]').count() === 0, 'Checklist indicators are not interactive fake checkboxes');
    const colors = await page.evaluate(() => Object.fromEntries(['Pass','NeedsFix','Unknown','Info'].map(status => [status,getComputedStyle(document.querySelector(`[data-valorant-status="${status}"] .valorant-row-status`)).color])));
    check(new Set(Object.values(colors)).size === 4, 'Verified, attention, unconfirmed, and information status colors stay visually distinct: ' + JSON.stringify(colors));
    check(await page.locator('[data-valorant-status="NeedsFix"] .valorant-check-mark').evaluate(element => getComputedStyle(element).color) === colors.NeedsFix, 'Attention icon uses the same amber as its status label');
    check((await page.locator('#valorantCheckRows article').evaluateAll(items => items.map(item => item.dataset.valorantStatus))).join('|') === 'BiosRequired|NeedsFix|RestartRequired|Missing|Unsupported|Unknown|Pass|Info', 'Attention rows appear first without hiding passing or informational rows');
    await page.locator('#valorantSearch').fill('Next step for TPM');
    check(await page.locator('#valorantCheckRows article').count() === 1 && await page.locator('[data-valorant-row="TPM 2.0"]').isVisible(), 'Search finds row-specific next steps');
    await page.locator('#valorantSearch').fill('no matching fixture here');
    check(await page.locator('#valorantNoMatches').isVisible(), 'Empty search result explains how to restore the full checklist');
    await page.locator('#valorantSearch').fill('');
    check(await page.locator('#valorantCheckRows article').count() === 8, 'Clearing search restores all checks');
    check(await page.locator('#valorantRepair').isEnabled() && await page.locator('#valorantRestore').isDisabled(), 'Only eligible Windows fixes are offered before backup exists');
    for (const phrase of ['Optional Vanguard on-demand requirements', 'official Riot Client', 'incompatible drivers', 'BIOS options', 'Registry settings alone cannot']) check((await checkBody()).includes(phrase), 'Scope states ' + phrase);
    check((await page.locator('#workspaceFooterText').innerText()).includes('VALORANT launch has not been verified'), 'Footer states the unverified game launch limitation');
    await page.locator('#valorantRepair').click();
    check((await runs()).length === 0 && await page.locator('#confirmOverlay').isVisible(), 'Repair requires the existing explicit review confirmation');
    const confirmation = await page.locator('#confirmMessage').innerText();
    for (const phrase of ['separate repair backup', 'security and boot settings', 'Vanguard service', 'affect performance', 'BIOS options are not changed', 'will not restart your PC automatically', 'game launch is not guaranteed']) check(confirmation.includes(phrase), 'Repair confirmation explains ' + phrase);
    await page.locator('#confirmCancel').click();
    check((await runs()).length === 0, 'Cancel does not send an action');
    await page.locator('#valorantRepair').click();
    await page.locator('#confirmAccept').click();
    let sent = (await runs()).at(-1);
    check(sent.key === 'windowsValorantRepair', 'Repair uses the standalone VALORANT route');
    assert.deepEqual(sent.payload, {}); checks++;
    check(await page.locator('#operationStages .operation-stage').count() === 1, 'Checker uses accurate current activity rather than inferred stage completions');
    await deliver({type:'operation',key:'windowsValorantRepair',done:false,success:true,value:45,message:'Fixture repair warning.',progressEvent:{state:'WARN',stepIndex:-1,stepTotal:0}});
    check(await page.locator('#operationLog [data-personal-state="WARN"]').count() === 1, 'Structured checker warnings retain their severity');
    check(await page.locator('#operationProgress').getAttribute('aria-valuenow') === '45', 'Checker percentage advances without fictitious step counts');
    const pending = report([row('VBS', 'RestartRequired'), row('Memory Integrity', 'RestartRequired')], { backupAvailable:true, restartRequired:true });
    await finish('windowsValorantRepair', true, { success:true, message:'Fixture: changes saved; restart required.', report:pending, restartRequired:true, changes:['VBS requested'], failures:[] });
    check(await page.locator('#operationStages .operation-stage.display-warning').count() === 1, 'Completed checker with warnings is not painted verified-green');
    check((await queries()).length === 3, 'Successful repair starts a fresh read-only check');
    check(await page.locator('#valorantStaleNotice').isVisible() && (await page.locator('#valorantStaleNotice').innerText()).includes('may be out of date'), 'Checklist from previous check is explicitly stale while refreshing');
    check(await page.locator('#valorantSummary .valorant-counts').getAttribute('aria-label') === 'Previous check counts', 'Loading counts cannot be confused with a fresh verification');
    check(await page.locator('#valorantRestartNotice').isVisible(), 'Action result immediately exposes its pending restart');
    check((await checkBody()).includes('Pending settings have not been verified as running'), 'Pending configuration does not claim security feature is running');
    check(await page.locator('#valorantRepair').isDisabled(), 'Repair is disabled while checking result');
    await load(pending);
    check(await page.locator('#valorantRepair').isDisabled() && await page.locator('#valorantRestore').isEnabled(), 'Pending-only state requests restart instead of repeated repair and retains restore');
    await load(report([row('VBS', 'NeedsFix', true)], { backupAvailable:true, restartRequired:true }));
    check(await page.locator('#valorantRepair').isDisabled() && await page.locator('#valorantRestore').isEnabled(), 'Restart requirement overrides a stale fixable row while keeping backup restore available');
    await page.locator('#valorantRestore').click();
    check((await page.locator('#confirmMessage').innerText()).includes('turn required security features off again'), 'Restore warns about the restored security state');
    await page.locator('#confirmAccept').click();
    sent = (await runs()).at(-1);
    check(sent.key === 'windowsValorantRestore', 'Restore uses only its separate repair backup route');
    assert.deepEqual(sent.payload, {}); checks++;
    const failedReport = report([row('VBS', 'NeedsFix', true)], { backupAvailable:true });
    await finish('windowsValorantRestore', false, { success:false, message:'Fixture: restore stopped on one setting.', report:failedReport, failures:[{ message:'Fixture policy could not be restored.' }] });
    check((await queries()).length === 4 && (await checkBody()).includes('Fixture policy could not be restored.'), 'Failure keeps its detailed report and refreshes backup/state');
    await deliver({ type:'query', key:'windowsValorantCheck', success:false, message:'Fixture recheck failed.' });
    check((await checkBody()).includes('previous check') && await page.locator('#valorantRepair').isDisabled() && await page.locator('#valorantRestore').isDisabled(), 'Failed refresh marks previous report stale and blocks actions');
    await page.locator('#valorantCheck').click();
    await load(failedReport);
    check(await page.locator('#valorantRestore').isEnabled() && await page.locator('#valorantRepair').isEnabled(), 'Successful recheck restores available actions');
    await page.locator('#valorantCheck').click();
    await load({ schema:99, rows:[] });
    check((await checkBody()).includes('did not return a complete report') && await page.locator('#valorantRepair').isDisabled(), 'Malformed schema cannot enable repair from stale data');
    await page.locator('#valorantCheck').click();
    await load(report([], { backupAvailable:true }));
    check((await checkBody()).includes('No checks were returned') && await page.locator('#valorantRepair').isDisabled() && await page.locator('#valorantRestore').isDisabled(), 'Empty report is not treated as eligible for repair or restore');
    await page.locator('#valorantCheck').click();
    await load(report([row('Opaque state', 'FutureStatus'), { ...row('Safe text <img src=x onerror=alert(1)>', 'Unknown', false, '<script>window.injected=true</script>'), stateLabel:'<img src=x onerror=alert(1)>', nextStep:'<script>window.injected=true</script>' }]));
    check((await page.locator('[data-valorant-status="FutureStatus"]').innerText()).includes('Could not verify'), 'Unknown future status is never treated as a pass');
    check(await page.locator('#valorantCheckRows script, #valorantCheckRows img').count() === 0 && (await checkBody()).includes('<script>'), 'Native report text is escaped');
    check(await page.locator('[data-valorant-status="Unknown"] [data-valorant-current]').innerText() === '<img src=x onerror=alert(1)>', 'Current-state text cannot inject HTML');
    await page.locator('[data-valorant-status="Unknown"] details summary').click();
    check((await page.locator('[data-valorant-status="Unknown"] details').innerText()).includes('<script>'), 'Expanded technical details remain escaped');
    await page.locator('#valorantCheck').click();
    const allPass = report([row('TPM 2.0', 'Pass'), row('Secure Boot', 'Pass'), row('Memory Integrity', 'Pass'), row('Vanguard', 'Pass')]);
    await load(allPass);
    const finalStatus = await page.locator('#workspaceStatus').evaluate(element => element.getAttribute('aria-label') || element.textContent);
    check(finalStatus === 'Checks completed', 'All passing checks do not claim a verified game launch: ' + finalStatus);
    check((await page.locator('#workspaceFooterText').innerText()).includes('VALORANT launch has not been verified') && await page.locator('#valorantRepair').isDisabled(), 'All pass still reports the testing limit and offers no redundant repairs');
    await page.locator('#workspaceBack').click();
    await page.locator('[data-workspace="personal"]').first().click();
    await deliver({ type:'query', key:'windowsPersonal', success:true, data:{ valorant:false, windowsSearch:'Enable', backupAvailable:false, securityEdition:true } });
    const choices = page.locator('input[type="radio"][name="personalValorant"]');
    check(await choices.count() === 2 && await choices.evaluateAll(inputs => inputs.every(input => !input.checked && !input.disabled && input.getClientRects().length)), 'Checker and Security Edition leave both VALORANT answers available and unselected');
    await page.locator('input[name="personalValorant"][value="yes"]').check();
    check(await page.locator('#personalApply').isDisabled(), 'A completed checker and one choice do not imply Search and Xbox preferences');
    check(await page.locator('#personalOldProfile').count() === 0, 'The retired Personal Settings profile is absent');
    await page.locator('#workspaceBack').click();
    await page.locator('.nav-button[data-view="repair"]').click();
    await page.locator('[data-screen="repair"] [data-workspace="valorant-checker"]').click();
    await page.evaluate(() => { window.TaC9Workspace.state.valorantLastResult = null; });
    let screenshotReport = report([row('TPM 2.0', 'Pass'), row('Secure Boot', 'BiosRequired'), row('Memory Integrity', 'NeedsFix', true), row('VBS', 'RestartRequired'), row('Vanguard', 'Missing'), row('DMA protection', 'Unknown'), row('Optional on-demand mode', 'Info')], { backupAvailable:true, restartRequired:true });
    if (process.env.TAC9_CHECKER_REPORT) {
      screenshotReport = JSON.parse(fs.readFileSync(process.env.TAC9_CHECKER_REPORT,'utf8').replace(/^\uFEFF/,''));
      if (screenshotReport.report) screenshotReport = screenshotReport.report;
      check(screenshotReport.schema === 1 && screenshotReport.rows.length === 19, 'Real read-only report fixture contains all nineteen checks');
      for (const item of screenshotReport.rows) check(typeof item.stateLabel === 'string' && item.stateLabel.length > 0 && typeof item.nextStep === 'string' && item.nextStep.length > 0, 'Real report has state and instruction: ' + item.id);
    }
    await load(screenshotReport);
    if (process.env.TAC9_CHECKER_REPORT) {
      check(await page.locator('#valorantCheckRows article').count() === 19, 'All real report rows render');
      for (const item of screenshotReport.rows) {
        const rendered=page.locator('[data-valorant-row]').filter({ has:page.locator('h3', { hasText:item.label }) });
        check(await rendered.locator('[data-valorant-current]').innerText() === item.stateLabel && await rendered.locator('[data-valorant-next]').innerText() === item.nextStep, 'Real report current state and instruction render exactly: ' + item.id);
      }
    }
    for (const viewport of [{ width:1600,height:1000 }, { width:1280,height:720 }, { width:390,height:844 }]) {
      await page.setViewportSize(viewport);
      await page.screenshot({ path:path.join(output, `valorant-checker-${viewport.width}.png`) });
      check(!await page.locator('#workspaceBody').evaluate(element => element.scrollWidth > element.clientWidth + 2), 'Checker content fits at ' + viewport.width);
      check(!await page.locator('#workspaceToolbar').evaluate(element => element.scrollWidth > element.clientWidth + 2), 'Checker toolbar fits at ' + viewport.width);
      check(!await page.locator('#workspaceLayer .workspace-header').evaluate(element => element.scrollWidth > element.clientWidth + 2), 'Checker header fits at ' + viewport.width);
      check(await page.locator('#workspaceBody').evaluate(element => element.clientHeight >= 180), 'Checklist retains usable vertical space at ' + viewport.width);
      if (viewport.width >= 1280) check(await page.evaluate(() => {
        const body=document.getElementById('workspaceBody').getBoundingClientRect();
        const fields=document.querySelector('#valorantCheckRows .valorant-check-fields').getBoundingClientRect();
        return fields.top >= body.top && fields.bottom <= body.bottom;
      }), 'First check current state and next step are fully visible without scrolling at ' + viewport.width);
    }
    check(errors.length === 0, 'No browser errors: ' + errors.join('; '));
    fs.writeFileSync(path.join(output, 'results.json'), JSON.stringify({ checks, errors, nativeActionsWereMocked:true, ui }, null, 2));
    console.log(`PASS: ${checks} VALORANT checker UI checks. All native queries/actions mocked. Screenshots: ${output}`);
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
