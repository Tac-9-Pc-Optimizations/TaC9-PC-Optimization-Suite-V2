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
const resultAt = reviewedApply.indexOf('Write-TaC9PremiumResult ($exitCode -eq 0)');
for (const gate of ['if ($exitCode -eq 0)', '$lastEvent -notmatch', 'elseif ($exitCode -eq 13', 'before Windows confirmed completion.']) {
  check(reviewedApply.indexOf(gate) >= 0 && reviewedApply.indexOf(gate) < resultAt, 'Completion check before reporting success: ' + gate);
}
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
    const apply = page.locator('#personalApply');
    const info = page.locator('details#personalWhatThisDoes');
    const summary = info.locator(':scope > summary');
    const choices = {
      reviewedPersonalSearch: ['Enable', 'Disable'],
      personalValorant: ['yes', 'no'],
      personalXbox: ['yes', 'no']
    };
    const radio = (name, value) => page.locator(`input[type="radio"][name="${name}"][value="${value}"]`);
    const answer = async (search, valorant, xbox) => {
      await radio('reviewedPersonalSearch', search).check();
      await radio('personalValorant', valorant).check();
      await radio('personalXbox', xbox).check();
    };
    const checkAnswers = async (expected, reason) => {
      const selected = await page.locator('#personalPlan input[type="radio"]:checked').evaluateAll(nodes =>
        Object.fromEntries(nodes.map(input => [input.name, input.value])));
      assert.deepEqual(selected, expected, reason); checks++;
      check(await apply.isDisabled() === (Object.keys(expected).length !== 3), reason + ' (Apply state)');
    };
    const checkBlocked = async reason => {
      const before = (await runs()).length;
      check(await apply.isDisabled(), reason + ' (disabled)');
      await apply.evaluate(button => button.click());
      check(!await page.locator('#confirmOverlay').isVisible() && (await runs()).length === before, reason);
    };

    const queryCount = async () => (await messages()).filter(x => x.action === 'query' && x.key === 'windowsPersonal').length;
    const readsBeforeOpen = await queryCount();
    await page.locator('[data-workspace="personal"]').first().click();
    check((await queryCount()) === readsBeforeOpen + 1, 'Opening Personal Settings loads reviewed profile by default');
    check(await summary.isVisible() && /what this does/i.test(await summary.textContent()), 'One What this does bar holds the scope');
    await page.locator('#personalMw4Nat').click();
    check(await page.locator('#mw4NatDialog').isVisible(), 'NAT requires a Personal Settings apply');
    await page.keyboard.press('Escape');
    check(await summary.isVisible() && !(await messages()).some(m => m.action === 'mw4Nat'), 'Closing NAT left the preset or launched an action');
    check(!await info.evaluate(element => element.open) && !await page.locator('#personalRecallNotice').isVisible(), 'Details start collapsed');
    check(await page.locator('#personalPlan input[type="radio"]').count() === 6, 'Exactly three Yes/No pairs');
    for (const [name, values] of Object.entries(choices)) {
      for (const [i, value] of values.entries()) {
        const input = radio(name, value);
        check(await input.isVisible() && await input.isEnabled(), name + ' has a visible, editable ' + value + ' option');
        check(await input.evaluate((el, text) => el.required && Array.from(el.labels).some(label => label.textContent.trim().toLowerCase() === text), i ? 'no' : 'yes'), name + ' is required and labels ' + value + ' correctly');
      }
    }
    await checkAnswers({}, 'Cold entry starts with no answers');
    check(await page.locator('#personalRestore').isDisabled(), 'Unconfirmed cold backup cannot be restored');
    await checkBlocked('Empty form cannot open confirmation');
    await radio('personalValorant', 'no').check();
    await checkBlocked('The first answer alone cannot open confirmation');
    await radio('personalXbox', 'no').check();
    await checkBlocked('Explicit Search choice is also required');
    await radio('reviewedPersonalSearch', 'Disable').check();
    const draft = { reviewedPersonalSearch:'Disable', personalValorant:'no', personalXbox:'no' };
    await checkAnswers(draft, 'Explicit No counts as an answer for every question');
    await apply.click();
    check(await page.locator('#confirmOverlay').isVisible() && !(await runs()).length, 'Cold form opens normal confirmation without dispatch or native readback');
    await page.locator('#confirmCancel').click();
    await load('windowsPersonal', { ...reviewed, valorant:true, xboxCompatible:true, backupAvailable:true });
    await checkAnswers(draft, 'A conflicting late native read preserves all three edits');
    check(await page.locator('#personalRestore').isEnabled(), 'A confirmed backup enables Restore');
    await deliver({ type:'query', key:'windowsPersonal', success:false, message:'Fixture license expired' });
    check(await page.locator('#workspaceBody [role="alert"]').innerText().then(s => s.includes('Fixture license expired')), 'License failure remains visible alongside editable choices');
    check(await page.locator('#personalApply').isDisabled() && await page.locator('#personalRestore').isDisabled(), 'Failed read invalidates previous backup and gates actions until retry succeeds');
    await radio('personalXbox', 'yes').check();
    await checkBlocked('Editing an answer cannot bypass a failed read');
    await radio('personalXbox', 'no').check();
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
    await checkAnswers(draft, 'Retry preserves all three draft choices');
    await page.locator('#workspaceBack').click();
    await page.locator('[data-workspace="personal"]').first().click();
    check(await page.locator('#personalRestore').isDisabled(), 'Reopening waits for a current backup check');
    await checkAnswers({}, 'Leaving and reopening clears draft answers');
    await load('windowsPersonal', { ...reviewed, valorant:true, xboxCompatible:true });
    check(await page.locator('#personalOldProfile').count() === 0, 'Retired profile is not selectable');
    await checkAnswers({}, 'Previous preferences do not answer for the user');
    check(await page.locator('#personalRestore').isDisabled(), 'Reviewed restore remains unavailable without its own backup');
    await radio('personalXbox', 'no').check();
    await radio('reviewedPersonalSearch', 'Disable').check();
    await checkBlocked('Unanswered VALORANT choice cannot start or confirm');
    check(!await info.evaluate(element => element.open), 'Making choices keeps the review collapsed');
    await summary.click();
    for (const id of ['personalRecallNotice', 'reviewedPersonalSearchState', 'planSearchHint', 'planValorantHint', 'planXboxHint', 'planTopics', 'planDebloat', 'planFiles']) {
      check(await info.locator('#' + id).isVisible(), id + ' is in the expanded review');
    }
    check((await page.locator('#workspaceBody').innerText()).includes('Printing is unavailable'), 'Approved print behavior is visible before applying');
    check(await page.locator('#planTopics details:not([open])').count() === 8, 'Windows details are initially collapsed');
    check(await page.locator('.plan-maintenance section').count() === 2, 'Debloat and Cleanup have separate steps');
    await page.locator('#planExpand').click();
    check(await page.locator('#planTopics details[open]').count() === 8, 'Expand all reveals all eight topic descriptions');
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
      'Remove installed apps on TaC9’s recommended list',
      'Scan recommended categories'
    ]) check(reviewedText.includes(description), 'Reviewed scope explains ' + description);
    check(await page.locator('#personalRecallNotice').isVisible(), 'Recall notice is visible before opening confirmation');
    check(await page.locator('#personalRecallNotice').evaluate(element => Boolean(element.compareDocumentPosition(document.getElementById('planTopics')) & Node.DOCUMENT_POSITION_FOLLOWING)), 'Recall snapshot notice precedes the complete settings review');
    check((await page.locator('#personalRecallNotice').innerText()).includes('Restore cannot recover deleted files, saved Explorer folder views or Recall snapshots.'), 'Recall notice clearly distinguishes settings restore from snapshot recovery');
    check(/Recycle Bin/i.test(reviewedText) && /delet|remove eligible/i.test(reviewedText), 'Expanded scope discloses permanent cleanup for Xbox No');
    await summary.click();
    await radio('personalValorant', 'yes').check();
    await apply.click();
    check((await page.locator('#confirmMessage').innerText()).includes('Enable supported Vanguard protections, including Memory Integrity and virtualization-based security where compatible. Allow required services to start. Restart and run VALORANT Checker to verify.'), 'VALORANT confirmation explains the supported changes and the restart check');
    check((await page.locator('#confirmMessage').innerText()).includes('Windows Search will be disabled'), 'Confirmation shows the selected Search behavior');
    const applyReview = await page.locator('#confirmMessage').innerText();
    check(applyReview.includes('It continues even if Windows cannot confirm a new restore point.'), 'Explain the optional Windows checkpoint before Apply');
    check(applyReview.includes('Recall snapshot saving by policy') && applyReview.includes('leaves the optional feature installed'), 'Apply confirmation describes the policy scope');
    check(applyReview.includes('delete existing Recall history') && applyReview.includes('Restore cannot recover saved folder views or deleted Recall history'), 'Apply confirmation explains the impact on stored snapshots');
    check(/Debloat/i.test(applyReview) && /Cleanup/i.test(applyReview) && /ask|optional|choose|offer/i.test(applyReview), 'Initial review separates optional maintenance from applying Windows settings');
    await page.locator('#confirmAccept').click();
    let sent = (await runs()).at(-1);
    check(sent.key === 'windowsApplyPersonal', 'Reviewed apply uses default action');
    assert.deepEqual(sent.payload, { valorant:true, windowsVirtualizationOff:false, windowsSearch:'Disable', xboxCompatible:false, confirmRecommendedMaintenance:false }); checks++;
    await complete('windowsApplyPersonal');
    await load('windowsPersonal', { ...reviewed, windowsSearch:'Disable', valorant:true, xboxCompatible:false, backupAvailable:true });
    await checkAnswers({}, 'Successful run clears all answers despite saved values');
    check(await page.locator('#personalRestore').isEnabled(), 'Restore remains available without new Apply answers');
    await page.locator('#personalRestore').click();
    check((await page.locator('#confirmMessage').innerText()).includes('deleted Recall history cannot be recovered'), 'Restore confirmation does not promise recovery of deleted Recall snapshots');
    await page.locator('#confirmAccept').click();
    check((await runs()).at(-1).key === 'windowsRestorePersonal', 'Reviewed restore uses reviewed action');
    await complete('windowsRestorePersonal');
    await load('windowsPersonal', { ...reviewed, valorant:false });
    await checkAnswers({}, 'Restore leaves Apply waiting for three fresh answers');
    check(await page.locator('#personalRestore').isDisabled(), 'Old backup does not leak into reviewed restore');
    await radio('reviewedPersonalSearch', 'Enable').check();
    await radio('personalValorant', 'no').check();
    await checkBlocked('Xbox must be explicitly answered before Apply');
    await radio('personalXbox', 'yes').check();
    if (!await info.evaluate(element => element.open)) await summary.click();
    check((await page.locator('#planValorantHint').innerText()).includes('BIOS/UEFI settings stay unchanged.'), 'Standard choice leaves firmware boundaries explicit');
    check(/Preserve .*Recycle Bin|Recycle Bin .*untouched/i.test(await page.locator('#planCleanup').innerText()), 'Expanded scope explains Xbox protection during cleanup');
    await summary.click();
    await apply.click();
    // The branded SVG stacks several fills and strokes of the same title.
    check(await page.getByRole('heading', {name:'Apply settings and turn off Windows virtualization and Memory Integrity?', exact:true}).isVisible(), 'No confirmation explicitly names both changes');
    check((await page.locator('#confirmMessage').innerText()).includes('Choosing No turns off the Windows hypervisor, virtualization-based security (VBS) and Memory Integrity after restart where allowed.'), 'No explains the requested settings and restart');
    check(await page.locator('#confirmCancel').evaluate(el => el === document.activeElement), 'No defaults to Cancel on the final confirmation');
    check((await page.locator('#confirmMessage').innerText()).includes('Xbox apps, services, captures, invitations and multiplayer network settings retain their current state.') && !(await page.locator('#confirmMessage').innerText()).includes('Recycle Bin across drives'), 'Xbox protection changes the review for the selected maintenance scope');
    check((await page.locator('#confirmMessage').innerText()).includes('This reduces protection and can prevent virtual machines and WSL2 from starting.'), 'Standard choice discloses security and compatibility effects');
    await page.locator('#confirmAccept').click();
    assert.deepEqual((await runs()).at(-1).payload, { valorant:false, windowsVirtualizationOff:true, windowsSearch:'Enable', xboxCompatible:true, confirmRecommendedMaintenance:false }); checks++;
    await complete('windowsApplyPersonal');
    await load('windowsPersonal', { ...reviewed, valorant:false });
    await answer('Enable', 'no', 'yes');
    await apply.click();
    await page.locator('#confirmAccept').click();
    const readsBeforeStop = await queryCount();
    await deliver({ type:'operation', key:'windowsApplyPersonal', done:true, success:false, value:40, message:'Stopped fixture.' });
    await deliver({ type:'operationResult', key:'windowsApplyPersonal', success:false, message:'Stopped fixture.', data:{} });
    check((await queryCount()) === readsBeforeStop + 1, 'Stopped run refreshes backup availability for recovery');
    await page.locator('#operationClose').click();
    await page.locator('#resultToastClose').click();
    await load('windowsPersonal', { ...reviewed, valorant:false, backupAvailable:true });
    check(await page.locator('#personalRestore').isEnabled(), 'Newly saved rollback is accessible after a failed run');
    await checkAnswers({ reviewedPersonalSearch:'Enable', personalValorant:'no', personalXbox:'yes' }, 'Failed run keeps the chosen answers available for retry');
    await page.locator('#workspaceBack').click();
    await page.locator('[data-workspace="personal"]').first().click();
    // The edition marker must never answer a required question for the user.
    for (const profile of [
      { query:'windowsPersonal', apply:'windowsApplyPersonal', data:reviewed }
    ]) {
      await load(profile.query, { ...profile.data, valorant:null, securityEdition:true });
      check(await radio('personalValorant', 'yes').isEnabled() && await radio('personalValorant', 'no').isEnabled(), profile.query + ' permits both Security Edition choices');
      await checkAnswers({}, profile.query + ' leaves Security Edition questions unanswered');
      for (const value of ['no','yes']) {
        await answer('Disable', value, 'no');
        await load(profile.query, { ...profile.data, valorant:value !== 'yes', securityEdition:true });
        await checkAnswers({ ...draft, personalValorant:value }, profile.query + ' a late state query preserves unsaved ' + value);
        await apply.click();
        check((await page.locator('#confirmTitle').innerText()).includes(value === 'yes' ? 'VALORANT-compatible' : 'turn off Windows virtualization and Memory Integrity'), profile.query + ' confirmation follows selection');
        await page.locator('#confirmAccept').click();
        const request = (await runs()).at(-1);
        check(request.key === profile.apply && request.payload.valorant === (value === 'yes') && request.payload.windowsVirtualizationOff === (value === 'no'), profile.query + ' sends explicit ' + value + ' despite edition marker');
        await complete(profile.apply);
        await load(profile.query, { ...profile.data, valorant:value === 'yes', securityEdition:true });
        await checkAnswers({}, profile.query + ' clears previously applied ' + value + ' after refresh');
      }
      await answer('Disable', 'no', 'no');
      await apply.click();
      await page.locator('#confirmAccept').click();
      await deliver({ type:'operation', key:profile.apply, done:true, success:false, value:40, message:'Stopped fixture.' });
      await deliver({ type:'operationResult', key:profile.apply, success:false, message:'Stopped fixture.', data:{} });
      await load(profile.query, { ...profile.data, valorant:true, securityEdition:true });
      await checkAnswers(draft, profile.query + ' failed apply refresh preserves the chosen standard profile');
      await page.locator('#operationClose').click();
      await page.locator('#resultToastClose').click();
      await load(profile.query, { ...profile.data, valorant:false, securityEdition:true });
      await checkAnswers(draft, profile.query + ' saved state and edition marker cannot override the retry draft');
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
    await answer('Enable', 'yes', 'no');
    await apply.click();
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
