const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const project = path.resolve(__dirname, '..');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(project, '../../design-mockups/tac9-blender-ui-test');
const output = path.join(project, 'test-artifacts/reviewed-personal-ui');
const adapter = fs.readFileSync(path.join(project, 'src/PremiumWindowsAction.ps1'), 'utf8');
const shell = fs.readFileSync(path.join(project, 'src/PremiumShell.cs'), 'utf8');
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
function action(name) {
  const match = adapter.match(new RegExp("            '" + name + "' \\{([\\s\\S]*?)\\n            \\}"));
  check(!!match, name + ' dispatch exists');
  return match[1];
}

// Inspect dispatch without running any Windows mutation or runner generator.
const reviewedApply = action('apply-personal');
check(reviewedApply.includes('New-TaC9ReviewedPersonalSettingsRunner'), 'Default action uses reviewed generator');
check(!reviewedApply.includes('New-TaC9PersonalSettingsRunner') && reviewedApply.includes('-WindowsSearchChoice $search'), 'Default action stays isolated and forwards the approved Search choice');
check(reviewedApply.indexOf('if ($exitCode -ne 0)') < reviewedApply.indexOf('Write-TaC9PremiumResult $true'), 'Reviewed failure is checked before success');
const reviewedRestore = action('restore-personal');
check(reviewedRestore.includes('Get-TaC9ReviewedPersonalBackup') && reviewedRestore.includes('New-TaC9ReviewedPersonalRestoreRunner') && reviewedRestore.includes('-PathType Leaf'), 'Reviewed restore accepts only its snapshot-file contract');
check(action('query-personal').includes('Get-TaC9ReviewedPersonalBackup'), 'Current query uses the reviewed backup provider');
for (const key of ['windowsApplyOldPersonal','windowsRestoreOldPersonal','windowsOldPersonal']) check(!shell.includes(key), key + ' retired from the shell');
for (const route of ['query-old-personal','apply-old-personal','restore-old-personal']) check(!adapter.includes("'" + route + "'"), route + ' retired from native dispatch');
for (const [key, route] of Object.entries({ windowsApplyPersonal:'apply-personal', windowsRestorePersonal:'restore-personal', windowsPersonal:'query-personal' })) {
  check(shell.includes(`normalized == "${key}") return Route("windows", "${route}"`), key + ' shell route exists');
}
const streaming = shell.slice(shell.indexOf('bool personalAction ='), shell.indexOf('Action<Dictionary<string, object>> personalProgress'));
for (const route of ['apply-personal', 'restore-personal']) check(streaming.includes('"' + route + '"'), route + ' retains detailed progress streaming');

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
    const load = (key, data) => deliver({ type:'query', key, success:true, data });
    const messages = () => page.evaluate(() => window.testMessages);
    const runs = async () => (await messages()).filter(message => message.action === 'run');
    const complete = async key => {
      await deliver({ type:'operation', key, done:true, success:true, value:100, title:'Complete', description:'Fixture only.' });
      await deliver({ type:'operationResult', key, success:true, message:'Fixture only.', data:{} });
      await page.locator('#operationClose').click();
      await page.locator('#resultToastClose').click();
    };
    const reviewed = { windowsSearch:'Enable', valorant:null, securityEdition:false, backupAvailable:false };

    await page.locator('[data-workspace="personal"]').first().click();
    check((await messages()).at(-1).key === 'windowsPersonal', 'Opening Personal Settings loads reviewed profile by default');
    const queryCount = async () => (await messages()).filter(x => x.action === 'query' && x.key === 'windowsPersonal').length;
    check(await page.locator('#personalRecallNotice').isVisible(), 'Cold first click immediately shows the disclosure');
    check(await page.locator('#personalValorant').inputValue() === '' && await page.locator('#reviewedPersonalSearch').inputValue() === '', 'Cold first click makes both unknown choices explicit');
    check(await page.locator('#personalRestore').isDisabled(), 'Unconfirmed cold backup cannot be restored');
    await page.locator('#personalApply').click();
    check(!await page.locator('#confirmOverlay').isVisible(), 'Empty form cannot open confirmation');
    await page.locator('#personalValorant').selectOption('no');
    await page.locator('#personalApply').click();
    check(!await page.locator('#confirmOverlay').isVisible(), 'Explicit Search choice is also required');
    await page.locator('#reviewedPersonalSearch').selectOption('Disable');
    await page.locator('#personalApply').click();
    check(await page.locator('#confirmOverlay').isVisible() && !(await runs()).length, 'Cold form opens normal confirmation without dispatch or native readback');
    await page.locator('#confirmCancel').click();
    await load('windowsPersonal', { ...reviewed, valorant:true, backupAvailable:true });
    check(await page.locator('#personalValorant').inputValue() === 'no' && await page.locator('#reviewedPersonalSearch').inputValue() === 'Disable', 'A conflicting late native read preserves both edits');
    check(await page.locator('#personalRestore').isEnabled(), 'A confirmed backup enables Restore');
    await deliver({ type:'query', key:'windowsPersonal', success:false, message:'Fixture license expired' });
    check(await page.locator('#workspaceBody [role="alert"]').innerText().then(s => s.includes('Fixture license expired')), 'License failure remains visible alongside editable choices');
    check(await page.locator('#personalApply').isDisabled() && await page.locator('#personalRestore').isDisabled(), 'Failed read invalidates previous backup and gates actions until retry succeeds');
    const queriesBeforeRetry = await queryCount();
    await page.locator('#personalRetryRead').click();
    check(await page.locator('#personalRetryRead').isDisabled() && await queryCount() === queriesBeforeRetry + 1, 'Retry sends one native request and locks while pending');
    await page.locator('#personalRetryRead').evaluate(button => button.click());
    check(await queryCount() === queriesBeforeRetry + 1, 'Repeat retry cannot overlap the first native read');
    await load('windowsPersonal', { backupAvailable:'true' });
    check(await page.locator('#personalRestore').isDisabled() && await page.locator('#personalRetryRead').isEnabled(), 'Malformed backup data stays unavailable and can be retried');
    await page.locator('#personalRetryRead').click();
    await load('windowsPersonal', { ...reviewed, backupAvailable:true });
    check(await page.locator('#personalRestore').isEnabled() && await page.locator('#personalApply').isEnabled() && !await page.locator('#personalRetryRead').count(), 'A healthy retry restores normal actions');
    check(await page.locator('#personalValorant').inputValue() === 'no' && await page.locator('#reviewedPersonalSearch').inputValue() === 'Disable', 'Retry preserves both draft choices');
    await page.locator('#workspaceBack').click();
    await page.locator('[data-workspace="personal"]').first().click();
    check(await page.locator('#personalRestore').isDisabled(), 'Reopening waits for a current backup check');
    await load('windowsPersonal', reviewed);
    check(await page.locator('#personalOldProfile').count() === 0, 'Retired profile is not selectable');
    assert.equal(await page.locator('#reviewedPersonalSearch').count(),1,'Windows Search');
    assert.equal(await page.locator('#personalValorant').count(),1,'VALORANT');
    assert.equal(await page.locator('#personalXbox').count(),1,'Xbox user control survives brand lettering refresh');
    assert.equal(await page.locator('#personalXbox').isChecked(),false,'Xbox is off on a fresh install'); checks+=4;
    check(await page.locator('#reviewedPersonalSearch').inputValue() === 'Enable', 'Search loads its independent saved preference');
    check(await page.locator('#personalRestore').isDisabled(), 'Reviewed restore remains unavailable without its own backup');
    check((await page.locator('#workspaceBody').innerText()).includes('Printing is unavailable'), 'Approved print behavior is visible before applying');
    const reviewedText = await page.locator('#workspaceBody').innerText();
    for (const description of [
      'Activity History publishing and uploads',
      'advertising ID, tailored experiences, and app-launch tracking',
      'Microsoft consumer promotions on supported Windows editions',
      'apply the supported location policy',
      'Disable IPv6 on eligible adapters',
      'Remove supported Widgets, Copilot and Office Hub packages',
      'PowerShell 7 telemetry',
      'Brave analytics and usage reporting on supported installations',
      'Notepad AI features where supported',
      'turn off Recall snapshot saving by policy and keep the optional feature installed',
      'minimize, maximize and taskbar animations',
      'MapsBroker) to Manual where present',
      'supported Windows Settings choices from TaC9’s reference PC',
      'Recommended Debloat, then scan and clean the recommended categories'
    ]) check(reviewedText.includes(description), 'Reviewed scope explains ' + description);
    check(await page.locator('#personalRecallNotice').isVisible(), 'Recall notice is visible before opening confirmation');
    check(await page.locator('#personalRecallNotice').evaluate(element => element.nextElementSibling.classList.contains('form-grid')), 'Recall snapshot notice precedes the complete settings review');
    check((await page.locator('#personalRecallNotice').innerText()).includes('Restore cannot recover deleted files, saved Explorer folder views or Recall snapshots.'), 'Recall notice clearly distinguishes settings restore from snapshot recovery');
    await page.locator('#personalApply').click();
    check((await runs()).length === 0 && !await page.locator('#confirmOverlay').isVisible(), 'Unanswered VALORANT choice cannot start or confirm');
    await page.locator('#personalValorant').selectOption('yes');
    await page.locator('#reviewedPersonalSearch').selectOption('Disable');
    await page.locator('#personalApply').click();
    check((await page.locator('#confirmMessage').innerText()).includes('Enable supported Vanguard settings, including Memory Integrity where compatible. Restart and recheck in VALORANT Checker.'), 'VALORANT confirmation explains the supported changes and the restart check');
    check((await page.locator('#confirmMessage').innerText()).includes('Windows Search will be disabled'), 'Confirmation shows the selected Search behavior');
    const applyReview = await page.locator('#confirmMessage').innerText();
    check(applyReview.includes('Recall snapshot saving by policy') && applyReview.includes('leaves the optional feature installed'), 'Apply confirmation describes the policy scope');
    check(applyReview.includes('delete existing Recall history') && applyReview.includes('Recall history cannot be recovered'), 'Apply confirmation explains the impact on stored snapshots');
    check(applyReview.includes('permanently deletes eligible files') && applyReview.includes('Recycle Bin across drives'), 'Confirmation discloses permanent cleanup');
    check(applyReview.includes('Recommended Debloat removes installed default selections'), 'Apply confirmation identifies the additions as automatic profile work');
    await page.locator('#confirmAccept').click();
    let sent = (await runs()).at(-1);
    check(sent.key === 'windowsApplyPersonal', 'Reviewed apply uses default action');
    assert.deepEqual(sent.payload, { valorant:true, windowsSearch:'Disable', xboxCompatible:false, confirmRecommendedMaintenance:true }); checks++;
    await complete('windowsApplyPersonal');
    await load('windowsPersonal', { ...reviewed, windowsSearch:'Disable', valorant:true, backupAvailable:true });
    check(await page.locator('#reviewedPersonalSearch').inputValue() === 'Disable', 'Reviewed Search preference survives the result refresh');
    check(await page.locator('#personalValorant').inputValue() === 'yes', 'Reviewed saved VALORANT preference is restored');
    await page.locator('#personalRestore').click();
    check((await page.locator('#confirmMessage').innerText()).includes('deleted Recall history cannot be recovered'), 'Restore confirmation does not promise recovery of deleted Recall snapshots');
    await page.locator('#confirmAccept').click();
    check((await runs()).at(-1).key === 'windowsRestorePersonal', 'Reviewed restore uses reviewed action');
    await complete('windowsRestorePersonal');
    await load('windowsPersonal', { ...reviewed, valorant:false });

    await load('windowsPersonal', { ...reviewed, valorant:false });
    check(await page.locator('#personalRestore').isDisabled(), 'Old backup does not leak into reviewed restore');
    await page.getByRole('switch', {name:'Xbox user'}).check();
    await page.locator('#personalApply').click();
    check((await page.locator('#confirmMessage').innerText()).includes('The Windows hypervisor, VBS, Memory Integrity and Hyper-V services will be disabled after restart.'), 'Standard choice describes Windows virtualization disable and restart');
    check((await page.locator('#confirmMessage').innerText()).includes('Xbox apps, services, captures, invitations and multiplayer network settings retain their current state.') && !(await page.locator('#confirmMessage').innerText()).includes('Recycle Bin across drives'), 'Xbox protection changes the review for the selected maintenance scope');
    check((await page.locator('#confirmMessage').innerText()).includes('This reduces Windows protection and affects Hyper-V and WSL2.'), 'Standard choice discloses security and compatibility effects');
    check((await page.locator('#workspaceBody').innerText()).includes('BIOS settings are unchanged.'), 'Standard choice leaves firmware boundaries explicit');
    await page.locator('#confirmAccept').click();
    assert.deepEqual((await runs()).at(-1).payload, { valorant:false, windowsSearch:'Enable', xboxCompatible:true, confirmRecommendedMaintenance:true }); checks++;
    await complete('windowsApplyPersonal');
    await load('windowsPersonal', { ...reviewed, valorant:false });
    await page.locator('#personalApply').click();
    await page.locator('#confirmAccept').click();
    await deliver({ type:'operation', key:'windowsApplyPersonal', done:true, success:false, value:40, message:'Stopped fixture.' });
    await deliver({ type:'operationResult', key:'windowsApplyPersonal', success:false, message:'Stopped fixture.', data:{} });
    check((await messages()).at(-1).key === 'windowsPersonal', 'Stopped run refreshes backup availability for recovery');
    await page.locator('#operationClose').click();
    await page.locator('#resultToastClose').click();
    await load('windowsPersonal', { ...reviewed, valorant:false, backupAvailable:true });
    check(await page.locator('#personalRestore').isEnabled(), 'Newly saved rollback is accessible after a failed run');
    // The edition marker supplies only an initial preference, not a forced choice.
    for (const profile of [
      { query:'windowsPersonal', apply:'windowsApplyPersonal', data:reviewed }
    ]) {
      await load(profile.query, { ...profile.data, valorant:null, securityEdition:true });
      check(await page.locator('#personalValorant').isEnabled(), profile.query + ' permits changing Security Edition preference');
      check(await page.locator('#personalValorant').inputValue() === 'yes', profile.query + ' defaults a new Security Edition preference to compatible');
      for (const value of ['no','yes']) {
        await page.locator('#personalValorant').selectOption(value);
        await load(profile.query, { ...profile.data, valorant:value !== 'yes', securityEdition:true });
        check(await page.locator('#personalValorant').inputValue() === value, profile.query + ' a late state query preserves unsaved ' + value);
        await page.locator('#personalApply').click();
        check((await page.locator('#confirmTitle').innerText()).includes(value === 'yes' ? 'VALORANT-compatible' : 'Apply'), profile.query + ' confirmation follows selection');
        await page.locator('#confirmAccept').click();
        const request = (await runs()).at(-1);
        check(request.key === profile.apply && request.payload.valorant === (value === 'yes'), profile.query + ' sends explicit ' + value + ' despite edition marker');
        await complete(profile.apply);
        await load(profile.query, { ...profile.data, valorant:value === 'yes', securityEdition:true });
        check(await page.locator('#personalValorant').inputValue() === value && await page.locator('#personalValorant').isEnabled(), profile.query + ' keeps saved ' + value + ' editable after refresh');
      }
      await page.locator('#personalValorant').selectOption('no');
      await page.locator('#personalApply').click();
      await page.locator('#confirmAccept').click();
      await deliver({ type:'operation', key:profile.apply, done:true, success:false, value:40, message:'Stopped fixture.' });
      await deliver({ type:'operationResult', key:profile.apply, success:false, message:'Stopped fixture.', data:{} });
      await load(profile.query, { ...profile.data, valorant:true, securityEdition:true });
      check(await page.locator('#personalValorant').inputValue() === 'no' && await page.locator('#personalValorant').isEnabled(), profile.query + ' failed apply refresh preserves the chosen standard profile');
      await page.locator('#operationClose').click();
      await page.locator('#resultToastClose').click();
      await load(profile.query, { ...profile.data, valorant:false, securityEdition:true });
      check(await page.locator('#personalValorant').inputValue() === 'no', profile.query + ' saved standard choice wins over edition default');
    }
    await load('windowsPersonal', { ...reviewed, valorant:false, securityEdition:true });
    for (const viewport of [{ width:1600, height:1000 }, { width:1280, height:720 }, { width:390, height:844 }]) {
      await page.setViewportSize(viewport);
      await page.screenshot({ path:path.join(output, `reviewed-personal-${viewport.width}.png`) });
      check(!await page.locator('#workspaceBody').evaluate(element => element.scrollWidth > element.clientWidth + 2), 'Reviewed content fits at ' + viewport.width);
      check(!await page.locator('#workspaceToolbar').evaluate(element => element.scrollWidth > element.clientWidth + 2), 'Profile selector fits at ' + viewport.width);
    }
    await page.setViewportSize({ width:1600, height:1000 });
    await page.locator('#workspaceBack').click();
    await page.locator('[data-workspace="personal"]').first().click();
    const readsBeforeApply = await queryCount();
    await page.locator('#personalValorant').selectOption('yes');
    await page.locator('#reviewedPersonalSearch').selectOption('Enable');
    await page.locator('#personalApply').click();
    await page.locator('#confirmAccept').click();
    await complete('windowsApplyPersonal');
    check(await queryCount() === readsBeforeApply && await page.locator('#personalRestore').isDisabled(), 'Completing Apply with a pending first read waits before refreshing the backup');
    await load('windowsPersonal', { ...reviewed, backupAvailable:true });
    check(await queryCount() === readsBeforeApply + 1 && await page.locator('#personalRestore').isDisabled(), 'Stale pre-Apply response starts one fresh read and cannot enable Restore');
    await load('windowsPersonal', { ...reviewed, backupAvailable:true });
    check(await page.locator('#personalRestore').isEnabled(), 'Post-Apply native response enables the confirmed backup');
    check((await messages()).every(message => !['windowsOldPersonal','windowsApplyOldPersonal','windowsRestoreOldPersonal'].includes(message.key)), 'No UI path requests retired actions');
    const choiceMatrix=await require('./Test-PersonalChoiceMatrix.cjs')({ page, load, runs, complete });
    check(choiceMatrix.length === 8, 'All eight Search/Xbox/VALORANT choices were submitted and reopened');
    check(errors.length === 0, 'No browser script errors: ' + errors.join('; '));
    fs.writeFileSync(path.join(output, 'results.json'), JSON.stringify({ checks, errors, choiceMatrix, nativeActionsWereMocked:true }, null, 2));
    console.log(`PASS: ${checks} current profile and retirement UI checks. All native actions mocked. Screenshots: ${output}`);
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
