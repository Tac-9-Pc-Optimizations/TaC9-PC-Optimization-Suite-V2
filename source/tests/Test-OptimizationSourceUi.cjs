const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const { createHash } = require('node:crypto');
const path = require('node:path');
const { chromium } = require('playwright');

// Test the same static files as WebView2. A disconnected bridge supplies fixture
// inventories and records every message. No Windows operation is implemented.
const project = path.resolve(__dirname, '..');
const ui = path.resolve(process.env.TAC9_UI_ROOT || path.join(project, 'build/v3/payload/TaC9/PremiumUI'));
const inventoryPath = process.env.TAC9_OPTIMIZATION_INVENTORY ||
  path.resolve(project, '../../github/TaC9-PC-Optimization-Suite-V2/source/settings/optimization-control-inventory.json');
const resultsDir = path.join(project, 'test-artifacts/optimization-source-ui');
const inventory = JSON.parse(fs.readFileSync(inventoryPath, 'utf8').replace(/^\uFEFF/, ''));
const asset = 'assets/optimization-source.json';
const catalog = JSON.parse(fs.readFileSync(path.join(ui, asset), 'utf8').replace(/^\uFEFF/, ''));
const origin = 'https://tac9-ui.test';
const splitLines = text => text.split(/\r\n|\r|\n/);
const sourceKey = 'data-optimization-source';
const selector = key => '[' + sourceKey + '="' + key + '"]';
const workspaces = ['personal', 'personal-tweaks', 'valorant-checker', 'cards', 'cache-cleanup',
  'startup-manager', 'windows-preferences', 'nic-gaming', 'services', 'registry', 'repair-tools', 'caution'];
const serviceKeys = inventory.services.entries.map(row => 'service:' + row.name);
const diagnosticSources = {
  'diagnostic:dismCheck': /dism\.exe"?\s+\/Online\s+\/Cleanup-Image\s+\/CheckHealth\s+\/English\b/i,
  'diagnostic:dismScan': /dism\.exe"?\s+\/Online\s+\/Cleanup-Image\s+\/ScanHealth\s+\/English\b/i,
  'diagnostic:sfcVerify': /sfc\.exe"?\s+\/verifyonly\b/i
};
const catalogCards = inventory.cards.map(card => ({
  order: card.id, name: card.name, soloOnly: card.soloOnly, selected: false,
  category: [17, 18, 19].includes(card.id) ? 'Windows Image Repair' : 'Windows',
  state: card.onDemand ? 'Action' : 'Mixed', description: '', summary: ''
}));
const stats = {cards: 0, trackedSettings: 0, cardRegistryRows: 0, services: 0, advanced: 0,
  advancedRegistryRows: 0, individualRegistryRows: 0, individualChoiceMenus: 0, individualSourceOpens: 0,
  individualRiskPrompts: 0, individualEffects: 0, realBrowserOpens: 0};

function readPersonalTweakFixture() {
  const command = `
    $ErrorActionPreference = 'Stop'
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    . '.\\Test-ReviewedPersonalSettings.ps1' -FixtureDefinitionsOnly
    Initialize-Fixture 'inspect-individual-source'
    $catalog = Get-TaC9RpsTweakCatalog
    if ($script:mutationCount) { throw 'Reading the catalog attempted to change Windows' }
    $catalog | ConvertTo-Json -Depth 8 -Compress
  `;
  return JSON.parse(execFileSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', command], {
    cwd: __dirname, encoding: 'utf8', maxBuffer: 4 * 1024 * 1024
  }));
}

function normalizedLines(text) {
  return text.replace(/\r\n/g, '\n');
}

function fullPersonalSource(entries) {
  return entries.map(entry => '===== ' + entry.label + ' =====\n' + entry.text).join('\n\n');
}

function checkCatalog() {
  assert.equal(catalog.version, 2);
  assert.ok(!Object.hasOwn(catalog,'files'), 'Full source files must stay out of the preview catalog');
  assert.equal(inventory.cards.length, 34);
  assert.equal(serviceKeys.length, 168);
  assert.equal(inventory.advancedControls.length, 8);
  const expected = [...workspaces, ...Object.keys(diagnosticSources), 'scheduled-tasks', 'logs', 'debloat', ...serviceKeys,
    ...inventory.cards.map(row => 'card:' + row.id), ...inventory.advancedControls.map(row => 'registry:' + row.id)];
  for (const key of expected) assert.ok(catalog.topics[key]?.length || catalog.groups[key]?.length, 'Missing source topic: ' + key);
  const groupKeys = key => catalog.groups[key].map(child => child.key).sort();
  assert.deepEqual(groupKeys('cards'), inventory.cards.map(card => 'card:' + card.id).sort());
  assert.deepEqual(groupKeys('services'), [...serviceKeys].sort());
  assert.deepEqual(groupKeys('registry'), inventory.advancedControls.map(row => 'registry:' + row.id).sort());
  assert.equal(groupKeys('windows-preferences').length, 47);
  const desktopChoices = catalog.topics['preference:desktop-icons'];
  for (const choice of desktopChoices.filter(section => /DesktopView/.test(section.text))) {
    assert.match(choice.text, /::DesktopView\(\$hidden,/);
    assert.match(choice.text, /Get-TaC9DesktopViewState/);
  }
  assert.ok(desktopChoices.some(section => /\$hidden = \$true/i.test(section.text)));
  assert.ok(desktopChoices.some(section => /\$hidden = \$false/i.test(section.text)));
  const notifications = catalog.topics['preference:notifications'];
  for (const expected of ['true', 'false']) {
    assert.ok(notifications.some(section => section.text.includes('Set-TaC9PreferenceNotifications -Enabled $' + expected)
      && section.text.includes('ToastEnabled')));
  }
  assert.ok(notifications.some(section => section.text.includes('SystemSettings_Notifications_ShowAppNotifications_ToggleSwitch')
    && section.text.includes('$toggle.Toggle()') && section.text.includes('::CreateToastNotifier(')));
  for (const id of ['this-pc', 'recycle-bin', 'user-files', 'network', 'control-panel']) {
    const choices = catalog.topics['preference:' + id];
    assert.ok(choices.some(section => /::DesktopView\(\$null,\$true,\$false\)/.test(section.text)
      && /Get-TaC9DesktopViewState -ReadItems/.test(section.text)),
      'Missing live Explorer namespace refresh for ' + id);
  }
  for (const [key, children] of Object.entries(catalog.groups)) {
    assert.equal(new Set(children.map(child => child.key)).size, children.length);
    for (const child of children) assert.ok(child.label && catalog.topics[child.key]?.length, 'Invalid group child: ' + child.key);
  }
  for (const [key, topic] of Object.entries(catalog.topics)) {
    for (const section of topic) {
      assert.ok(section.label && typeof section.text === 'string' && section.text.trim(), 'Empty excerpt in ' + key);
      assert.ok(!Object.hasOwn(section,'file') && !Object.hasOwn(section,'line'), 'Shared-file pointer in ' + key);
    }
  }
  for (const [key, pattern] of Object.entries(diagnosticSources)) {
    const code = catalog.topics[key].map(entry => entry.text).join('\n');
    assert.match(code, pattern, key);
    assert.doesNotMatch(code, /\/(?:RestoreHealth|scannow|StartComponentCleanup|ResetBase)\b/i, key);
  }
  const repair = n => catalog.topics['card:'+n].map(entry=>entry.text).join('\n');
  assert.match(repair(17),/restorehealth/i); assert.match(repair(17),/scannow/i);
  assert.match(repair(18),/restorehealth/i); assert.doesNotMatch(repair(18),/\bsfc(?:\.exe)?\b|scannow|function\s+|Write-TaC9/i);
  assert.match(repair(19),/scannow/i); assert.doesNotMatch(repair(19),/\bdism(?:\.exe)?\b|restorehealth|function\s+|Write-TaC9/i);
}

async function attachBrowser(browser, interceptSource) {
  const context = await browser.newContext({ viewport: { width: 1480, height: 950 }, reducedMotion: 'reduce', serviceWorkers: 'block' });
  const page = await context.newPage();
  page.setDefaultTimeout(10000);
  page.setDefaultNavigationTimeout(30000);
  const dataRequests = [], offsite = [], errors = [];
  page.on('pageerror', err => errors.push(err.message));
  await context.addInitScript(() => {
    window.testNativeMessages = [];
    const handlers = [];
    window.chrome = window.chrome || {};
    window.chrome.webview = {
      postMessage: raw => window.testNativeMessages.push(typeof raw === 'string' ? JSON.parse(raw) : raw),
      addEventListener: (type, handler) => { if (type === 'message') handlers.push(handler); }
    };
    window.testDeliver = message => handlers.forEach(handler => handler({ data: message }));
  });
  const mime = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.css': 'text/css',
    '.glb': 'model/gltf-binary', '.png': 'image/png', '.ttf': 'font/ttf', '.jpg': 'image/jpeg',
    '.woff2': 'font/woff2', '.webp': 'image/webp', '.svg': 'image/svg+xml' };
  await context.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (url.origin !== origin) { offsite.push(url.origin); return route.abort(); }
    const relative = decodeURIComponent(url.pathname.slice(1)) || 'index.html';
    const file = path.resolve(ui, relative);
    if (!file.startsWith(ui + path.sep) || !fs.statSync(file, { throwIfNoEntry: false })?.isFile()) {
      return route.fulfill({ status: 404, body: '' });
    }
    if (relative === asset) {
      dataRequests.push(url.pathname);
      if (interceptSource && await interceptSource(route, dataRequests.length)) return;
    }
    return route.fulfill({ contentType: mime[path.extname(file)] || 'application/octet-stream', path: file });
  });
  await page.goto(origin);
  await page.waitForFunction(() => window.TaC9Workspace && window.TaC9Native && window.TaC9OptimizationSource);
  await page.addStyleTag({ content: '#bootSplash {display:none!important;}' });
  await page.evaluate(() => document.body.classList.remove('booting'));
  await page.locator('.nav-button[data-view="suite"]').click();
  assert.equal(dataRequests.length, 0, 'Source catalog was loaded before inspection');
  return { context, page, dataRequests, offsite, errors };
}

async function deliver(page, key, data) {
  await page.evaluate(({ key, data }) => {
    const last = window.testNativeMessages.findLast(m => m.action === 'query' && m.key === key);
    if (last?.payload?.requestId && !Array.isArray(data)) data.requestId = last.payload.requestId;
    window.testDeliver({ type: 'query', key, data, success: true });
  }, { key, data });
}

async function openWorkspace(page, key) {
  await page.evaluate(() => window.TaC9Workspace.close());
  await page.locator('.command-catalog [data-workspace="' + key + '"]').click();
}

async function captureTweakScreen(page, name) {
  const target = process.env.TAC9_CAPTURE_PATH;
  if (!target) return;
  fs.mkdirSync(target, {recursive: true});
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({path: path.join(target, name + '.png')});
}

async function reviewTweakRisk(page, catalog, action, capture = false) {
  const dialog = page.locator('#personalTweaksRisk');
  const check = dialog.locator('#tweaksRiskCheck');
  const proceed = dialog.locator('#tweaksRiskContinue');
  const writes = page.locator('#workspaceBody select[data-personal-choice] option[data-write-action]');
  await dialog.waitFor({state:'visible'});
  stats.individualRiskPrompts++;
  assert.ok(await dialog.evaluate(el => el.matches(':modal')), 'The warning blocks the underlying workspace');
  assert.match(await dialog.innerText(), /rstrui\.exe/i, 'Explain how to open System Restore');
  assert.ok(!await check.isChecked() && await proceed.isDisabled(), 'Every entry requires a fresh decision');
  await deliver(page, 'windowsPersonalTweaks', catalog);
  assert.ok(await dialog.isVisible(), 'A fresh inventory response cannot dismiss the warning');
  assert.ok(await writes.count() > 0, 'The read-only inventory loaded behind the prompt');
  assert.ok(await writes.evaluateAll(options => options.every(option => option.disabled)), 'Write actions are disabled before consent');
  if (capture) await captureTweakScreen(page, 'individual-risk');
  if (action === 'escape') await page.keyboard.press('Escape');
  else if (action === 'back') await dialog.locator('#tweaksRiskBack').click();
  else {
    await check.check();
    assert.ok(await proceed.isEnabled(), 'Consent enables Continue');
    assert.ok(await writes.evaluateAll(options => options.every(option => option.disabled)), 'Checking the box alone cannot enable writes');
    await proceed.click();
  }
  await dialog.waitFor({state:'detached'});
  if (action !== 'continue') {
    await page.locator('#workspaceLayer').waitFor({state:'hidden'});
    assert.ok(await page.locator('.command-catalog [data-workspace="personal-tweaks"]').isVisible());
  } else {
    assert.ok(await writes.evaluateAll(options => options.length > 0 && options.every(option => !option.disabled)), 'Continue unlocks eligible actions');
    if (capture) await captureTweakScreen(page, 'individual');
  }
}

async function view(page, button, key, options = {}) {
  const count = await page.evaluate(() => window.testNativeMessages.length);
  const dialog = page.locator('#optimizationSourceDialog');
  await button.focus();
  if (options.key) await page.keyboard.press(options.key);
  else await button.click();
  await dialog.waitFor({ state: 'visible' });
  await page.waitForFunction(() => document.querySelector('#optimizationSourceCode').textContent.trim().length > 0);
  const rendered = await page.locator('#optimizationSourceCode').textContent();
  const entries = catalog.topics[key]?.length ? catalog.topics[key] : catalog.topics[catalog.groups[key]?.[0]?.key];
  if (options.inline !== undefined) assert.equal(normalizedLines(rendered), normalizedLines(options.inline));
  else assert.equal(rendered, key === 'personal' ? fullPersonalSource(entries) : entries[0].text, 'Wrong source for ' + key);
  assert.equal(await dialog.locator('#optimizationSourceCopy').isVisible(), key === 'personal');
  if (!catalog.groups[key]?.length) assert.ok(await page.locator('#optimizationSourceGroup').isHidden());
  if (options.registry) {
    const details = dialog.locator('#optimizationSourceDetails');
    assert.equal(await details.evaluate(el=>el.open),false);
    await details.getByText('Registry values',{exact:true}).click();
    assert.equal(await details.locator('pre').innerText(),options.registry);
    assert.equal(await page.locator('#optimizationSourceCode').textContent(),rendered);
  }
  assert.equal(await page.locator('#optimizationSourceCode script,#optimizationSourceCode img').count(), 0);
  if (options.files) {
    const select = page.locator('#optimizationSourceFile');
    const files = entries;
    const fullProfile = key === 'personal';
    assert.equal(await select.locator('option').count(), files.length + (fullProfile ? 1 : 0));
    assert.equal(await select.isVisible(), fullProfile || files.length > 1);
    for (let n = 0; n < files.length; n++) {
      if (fullProfile || files.length > 1) await select.selectOption(String(n));
      assert.equal(await page.locator('#optimizationSourceCode').textContent(),files[n].text, 'Incorrect excerpt for ' + key);
    }
  }
  if (options.group) {
    const children = catalog.groups[key];
    const select = page.locator('#optimizationSourceControl');
    assert.equal(await select.locator('option').count(), children.length + (catalog.topics[key]?.length ? 1 : 0), 'Missing offline controls for ' + key);
    for (const child of children) {
      assert.ok(await select.locator('option').evaluateAll((options, id) => options.some(option => option.value === id), child.key));
    }
    const target = children.at(-1);
    await select.selectOption(target.key);
    const selected = await page.locator('#optimizationSourceCode').textContent();
    assert.ok(catalog.topics[target.key].some(section => section.text === selected),
      'Offline control ' + target.key + ' did not load the matching source');
  }
  if (options.backdrop) await page.mouse.click(1, 1);
  else if (options.closeButton) await page.locator('#optimizationSourceClose').click();
  else await page.keyboard.press('Escape');
  await dialog.waitFor({ state: 'hidden' });
  assert.ok(await button.evaluate(el => document.activeElement === el), 'Focus did not return from ' + key);
  assert.equal(await page.evaluate(() => window.testNativeMessages.length), count, 'Inspecting ' + key + ' sent a native action');
  stats.realBrowserOpens++;
}

async function verifyEntries(page, wrapper, keys) {
  const actual = await wrapper.locator('button[' + sourceKey + ']').evaluateAll(buttons =>
    buttons.map(button => button.getAttribute('data-optimization-source')));
  for (const key of keys) assert.ok(actual.includes(key), 'Missing visible entry binding: ' + key);
}

async function verifyPersonalRegistryRows(page) {
  const catalog = readPersonalTweakFixture();
  assert.equal(catalog.items.length, 34);
  for (const action of ['back', 'escape', 'continue']) {
    await openWorkspace(page, 'personal-tweaks');
    await reviewTweakRisk(page, catalog, action, action === 'continue');
  }
  const list = page.locator('#workspaceBody .personal-tweak-list');
  const allRows = list.locator('article[data-settings-row]');
  await allRows.first().waitFor();
  const rendered = await allRows.evaluateAll(rows => rows.map(row => {
    const details = row.querySelector('details');
    const source = row.querySelector('button[data-personal-source]');
    const menu = row.querySelector('select[data-personal-choice]');
    const effect = row.querySelector('.tweak-effect');
    return {id: row.dataset.settingsRow, expanded: details?.open, summary: details?.querySelector('summary')?.textContent.trim(),
      effect: effect?.getClientRects().length ? effect.innerText.trim() : '',
      raw: details?.querySelector('pre')?.textContent, source: source?.dataset.personalSource,
      choices: menu ? [...menu.options].filter(option => !option.disabled && ['apply','reset','undo'].includes(option.value)).map(option => option.value) : null,
      inspect: !!menu?.querySelector('option[value="source"]:enabled'),
      applyLabel: menu?.querySelector('option[value="apply"]')?.textContent,
      resetLabel: menu?.querySelector('option[value="reset"]')?.textContent,
      state: menu?.selectedOptions[0]?.textContent, disabled: menu?.disabled,
      separate: !!source && !!menu && !details?.contains(source) && !details?.contains(menu)
        && !source.contains(menu) && !row.querySelector('[role="switch"],input[type="range"]')};
  }));
  // Display order follows category, while registry values and actions still belong to the original ID.
  assert.deepEqual(rendered.map(row => row.id).sort(), catalog.items.map(item => item.id).sort());
  const byId = new Map(catalog.items.map(item => [item.id, item]));
  for (const row of rendered) {
    const item = byId.get(row.id);
    assert.ok(row.effect && row.effect !== item.label && row.effect !== item.description,
      'Missing plain-language effect for ' + item.id);
    stats.individualEffects++;
    assert.ok(item.registryValues?.trim(), 'Missing registry values for ' + item.id);
    assert.equal(row.expanded, false, item.id);
    assert.equal(row.summary, 'Registry values', item.id);
    assert.equal(normalizedLines(row.raw), normalizedLines(item.registryValues), item.id);
    assert.equal(row.source, item.id);
    const choices = [
      ...(item.available ? ['apply'] : []),
      ...(item.canReset ? ['reset'] : []),
      ...(item.canUndo ? ['undo'] : [])
    ];
    assert.deepEqual(row.choices, choices, item.id);
    assert.equal(row.state, item.state, item.id);
    assert.equal(row.disabled, false, item.id + ' dropdown should be clickable');
    assert.ok(row.inspect, item.id + ' must offer a read-only source choice');
    assert.equal(typeof item.canReset, 'boolean', item.id);
    if (item.available) assert.equal(row.applyLabel, 'Apply', item.id);
    if (item.canReset) assert.equal(row.resetLabel, 'Delete tweak (reset to default)', item.id);
    assert.ok(row.separate, 'Controls must be independent for ' + item.id);
    stats.individualChoiceMenus++;
  }
  stats.individualRegistryRows = rendered.length;
  for (const item of catalog.items) {
    const id = item.id;
    const row = list.locator('article[data-settings-row="' + id + '"]');
    const details = row.locator('details');
    const summary = details.locator('summary');
    const button = row.getByRole('button', {name: /view source/i});
    const menu = row.getByRole('combobox');
    const menuState = () => menu.evaluate(el => [el.value, el.selectedOptions[0].textContent, el.disabled]);
    const beforeChoice = await menuState();
    const beforeMessages = await page.evaluate(() => window.testNativeMessages.length);
    await menu.click();
    assert.ok(await menu.evaluate(el => el.matches(':open')), id + ' failed to open with the mouse');
    await page.keyboard.press('Escape');
    assert.deepEqual(await menuState(), beforeChoice, id + ' changed while inspecting choices');
    assert.equal(await page.evaluate(() => window.testNativeMessages.length), beforeMessages, id + ' sent a message on open');
    await summary.focus();
    await summary.press('Enter');
    assert.equal(await details.evaluate(el => el.open), true, id);
    assert.ok(await page.locator('#optimizationSourceDialog').isHidden());
    assert.deepEqual(await menuState(), beforeChoice, id);
    assert.equal(await list.locator('details[open]').count(), 1, 'Opening one row expanded its siblings');
    await button.focus();
    await button.press('Space');
    const dialog = page.locator('#optimizationSourceDialog');
    await dialog.waitFor({state:'visible'});
    const files = dialog.locator('#optimizationSourceFile');
    assert.equal(Boolean(item.undoSource),item.canUndo);
    assert.deepEqual(await files.locator('option').allTextContents(), ['Apply source', 'Reset source', ...(item.canUndo ? ['Undo source'] : [])]);
    const code = dialog.locator('#optimizationSourceCode');
    assert.equal(normalizedLines(await code.textContent()), normalizedLines(item.applySource), id + ' apply');
    await files.selectOption({index:1});
    assert.ok(item.resetSource?.trim(), 'Missing reset source for '+id);
    assert.equal(normalizedLines(await code.textContent()), normalizedLines(item.resetSource), id + ' reset');
    if (item.canUndo) {
      await files.selectOption({index:2});
      assert.equal(normalizedLines(await code.textContent()), normalizedLines(item.undoSource), id + ' undo');
    }
    await page.keyboard.press('Escape');
    await dialog.waitFor({state:'hidden'});
    assert.ok(await button.evaluate(el => document.activeElement === el), 'Return focus to ' + id);
    assert.ok(await details.evaluate(el => el.open), 'Closing source lost expanded registry values for ' + id);
    assert.deepEqual(await menuState(), beforeChoice, id);
    assert.equal(await page.evaluate(() => window.testNativeMessages.length), beforeMessages, 'Reading ' + id + ' contacted the native bridge');
    if (id === 'game-mode') {
      await page.locator('#personalTweakSearch').fill('Fast Startup');
      assert.equal(await row.count(), 0);
      await page.locator('#personalTweakSearch').fill('');
      assert.ok(await details.evaluate(el => el.open), 'Filter reset lost the expanded registry values');
      await page.locator('#personalTweakRefresh').click();
      await deliver(page, 'windowsPersonalTweaks', catalog);
      assert.ok(await details.evaluate(el => el.open), 'Refresh lost the expanded registry values');
    }
    await summary.click();
    assert.equal(await details.evaluate(el => el.open), false, id);
    stats.individualSourceOpens++;
  }
  // The heading still provides the editable recovery view, independently of source inspection.
  const item = catalog.items.find(entry => entry.id === 'game-mode');
  await list.locator('[data-personal-tweak-id="game-mode"]').click();
  assert.equal(normalizedLines(await page.locator('#personalSourceCode').textContent()), normalizedLines(item.applySource));
  assert.equal(await page.locator('#personalUndoSource').isVisible(), item.canUndo);
  await page.locator('#personalResetSource').click();
  assert.equal(normalizedLines(await page.locator('#personalSourceCode').textContent()), normalizedLines(item.resetSource));
  await page.evaluate(() => window.TaC9Workspace.close());
  // A previous Continue cannot carry over to a fresh entry from the Personal Settings page.
  await openWorkspace(page, 'personal');
  await deliver(page, 'windowsPersonal', {backupAvailable: false, windowsSearch: 'Enable'});
  await page.locator('#personalWhatThisDoes > summary').click();
  await page.locator('#personalBrowseTweaks').click();
  await reviewTweakRisk(page, catalog, 'continue');
  await page.evaluate(() => window.TaC9Workspace.close());
}

async function verifyMainAndCards(page) {
  const main = page.locator('.command-catalog');
  await verifyEntries(page, main, workspaces);
  for (const key of workspaces) {
    await view(page, main.locator(selector(key)).first(), key, {
      key: 'Enter', files: key === 'personal', group: Boolean(catalog.groups[key]), backdrop: key === 'cards'
    });
    assert.ok(await page.locator('#workspaceLayer').isHidden(), 'Reading source opened ' + key);
    assert.equal(await page.locator('#personalTweaksRisk').count(), 0, 'Reading source does not open a write consent dialog');
  }
  console.log('Verified source from every command-center entry before any inventory query.');
  await openWorkspace(page, 'cards');
  await deliver(page, 'windowsCatalog', catalogCards);
  await verifyEntries(page, page.locator('#workspaceBody'), inventory.cards.map(card => 'card:' + card.id));
  for (const card of inventory.cards) {
    const key = 'card:' + card.id;
    const source = page.locator('#workspaceBody .control-row ' + selector(key));
    await view(page, source, key);
    await page.locator('[data-card-view="' + card.id + '"]').click();
    const rows = card.trackedSettings.map(setting => ({
      id: setting.id, name: setting.name, current: 'Fixture', target: 'Fixture target',
      registryValues: ['Registry', 'RegistryAbsent', 'RegistryToken'].includes(setting.type)
        ? 'HKCU:\\Software\\TaC9\\Fixture\n' + setting.id + ' <sample>' : '',
      canApply: true, canRestore: true, state: 'NotApplied'
    }));
    const cardSettings = { order: card.id, name: card.name, state: card.onDemand ? 'Action' : 'Mixed',
      canApplyCard: true, rows, summary: 'Fixture setting details' };
    await deliver(page, 'windowsCardSettings', cardSettings);
    const rowButtons = page.locator('#windowsSettingsTable tbody tr button[data-optimization-source]');
    assert.equal(await rowButtons.count(), rows.length, card.name + ' row-level source');
    assert.deepEqual(await rowButtons.evaluateAll(buttons=>buttons.map(button=>button.dataset.optimizationSource)),
      rows.map(row=>key+':'+row.id));
    const registryData = await page.locator('#windowsSettingsTable tbody tr').evaluateAll(tableRows => tableRows.map(tr => {
      const details = tr.querySelector('details.pref-source');
      if (!details) return '';
      const source = tr.querySelector('button[data-optimization-source]');
      if (!source || details.contains(source) || details.querySelector('sample') ||
          details.querySelector('summary')?.textContent.trim() !== 'Registry values') return null;
      return details.querySelector('pre')?.textContent;
    }));
    assert.deepEqual(registryData, rows.map(row => row.registryValues), card.name + ' registry disclosure');
    stats.cardRegistryRows += registryData.filter(Boolean).length;
    if (card.id === 1) {
      const details = page.locator('#windowsSettingsTable tbody tr').first().locator('details.pref-source');
      const before = await page.evaluate(() => window.testNativeMessages.length);
      await details.locator('summary').click();
      assert.ok(await details.evaluate(el => el.open));
      assert.equal(await page.evaluate(() => window.testNativeMessages.length), before);
      await page.locator('#windowsSettingsRefresh').click();
      await deliver(page, 'windowsCardSettings', cardSettings);
      assert.ok(await details.evaluate(el => el.open), 'Refreshing a card lost the expanded registry entry');
      assert.equal(await page.locator('#windowsSettingsTable details[open]').count(), 1);
    }
    if (rows.length) await view(page, rowButtons.first(), key+':'+rows[0].id,
      {inline:rows[0].registryValues || 'TaC9 target: Fixture target\nCurrent: Fixture'});
    stats.trackedSettings += rows.length;
    stats.cards++;
    await page.locator('#workspaceBack').click();
  }
  assert.equal(stats.trackedSettings, 267);
  assert.equal(stats.cardRegistryRows, 228);
  console.log('Verified all 34 card scripts and source entry points for 267 tracked settings.');
  for (const [key, order] of [['repair-tools', 17], ['caution', 27]]) {
    await openWorkspace(page, key);
    await deliver(page, 'windowsCatalog', catalogCards);
    await view(page, page.locator('#workspaceBody ' + selector('card:' + order)), 'card:' + order);
  }
}

async function selectRepairSourceTab(page, tab) {
  const button = page.locator('[data-screen="repair"] [data-repair-page="' + tab + '"]');
  await button.click();
  assert.equal(await button.getAttribute('aria-pressed'), 'true');
  assert.equal(await page.locator('#repairDiagnostics').isVisible(), tab === 'diagnostics');
  assert.equal(await page.locator('#repairChanges').isVisible(), tab === 'repairs');
}

async function verifyOtherWorkspaces(page) {
  await openWorkspace(page, 'personal');
  await deliver(page, 'windowsPersonal', { backupAvailable: true, windowsSearch: 'Enable' });
  await view(page, page.locator('#workspaceSourceButton'), 'personal', {key:'Enter',files:true});
  assert.equal(await page.locator('#personalWhatThisDoes').evaluate(el => el.open), false);
  await page.locator('#personalWhatThisDoes > summary').click();
  for (const key of ['debloat', 'cache-cleanup']) {
    await view(page, page.locator('#workspaceBody ' + selector(key)), key);
  }
  await openWorkspace(page, 'services');
  await deliver(page, 'windowsPersonal', { backupAvailable: false, windowsSearch: 'Enable' });
  await deliver(page, 'windowsServices', inventory.services.entries);
  const services = page.locator('#workspaceBody');
  await verifyEntries(page, services, serviceKeys);
  for (const key of [serviceKeys[0], serviceKeys.at(-1)]) await view(page, services.locator(selector(key)), key);
  stats.services = serviceKeys.length;
  await openWorkspace(page, 'registry');
  await deliver(page, 'windowsRegistry', inventory.advancedControls.map(row => ({ ...row, options: row.choices })));
  for (const row of inventory.advancedControls) {
    const key = 'registry:' + row.id;
    const disclosure = page.locator('#workspaceBody [data-advanced-values="' + row.id + '"]');
    if (row.id === 'TSC_SYNC_POLICY') {
      assert.equal(await disclosure.count(), 0, 'TSC uses BCD');
    } else {
      const definition = catalog.advancedRegistryValues[row.id];
      const beforeMessages = await page.evaluate(() => window.testNativeMessages.length);
      await disclosure.locator('summary').click();
      const raw = normalizedLines(await disclosure.locator('pre').textContent());
      if (definition.valuePath) {
        assert.ok(raw.includes(definition.valuePath), row.id + ' registry path');
        for (const choice of row.choices) {
          assert.ok(raw.includes(choice.label), row.id + ' choice ' + choice.label);
          assert.ok(raw.includes(choice.value === 'DEFAULT' ? 'Remove this value' : choice.value), row.id + ' registry value');
        }
      } else {
        for (const lines of Object.values(definition.directWrites)) {
          for (const line of splitLines(lines)) assert.ok(raw.includes(line), row.id + ' direct write ' + line);
        }
      }
      assert.equal(await disclosure.locator('summary').innerText(), 'Registry values');
      assert.equal(await page.evaluate(() => window.testNativeMessages.length), beforeMessages);
      stats.advancedRegistryRows++;
    }
    await view(page, page.locator('#workspaceBody ' + selector(key)), key);
    stats.advanced++;
  }
  await openWorkspace(page, 'startup-manager');
  for (const [key, query] of [['startup-manager', 'windowsStartupApps'], ['scheduled-tasks', 'windowsScheduledTasks']]) {
    if (key === 'scheduled-tasks') await page.locator('[data-start-tab="tasks"]').click();
    const command = 'C:\\Apps\\Startup <fixture>.exe --local';
    await deliver(page, query, { items: [{id:'local-fixture', name:'Fixture <label>', action:command, supported:true, enabled:true}] });
    const rowKey = (key === 'scheduled-tasks' ? 'task:' : 'startup:')+'local-fixture';
    const trigger = page.locator('[data-settings-row="local-fixture"] ' + selector(rowKey));
    await view(page, trigger, rowKey, {inline:command});
  }
  await openWorkspace(page, 'windows-preferences');
  const preferenceKey = catalog.groups['windows-preferences'][0].key;
  const preferenceId = preferenceKey.slice('preference:'.length);
  await deliver(page, 'windowsPreferences', {items:[{id:preferenceId, name:'Fixture preference', category:'Desktop',
    available:true, currentChoice:'on', options:[{id:'on',label:'On'},{id:'off',label:'Off'}], source:'Fixture registry path'}]});
  const preference = page.locator('[data-pref-id="' + preferenceId + '"]');
  await preference.locator('details summary').click();
  assert.ok((await preference.innerText()).includes('Fixture registry path'));
  await view(page, preference.locator(selector(preferenceKey)), preferenceKey, {registry:'Fixture registry path'});
  await openWorkspace(page, 'cache-cleanup');
  await page.locator('#cleanupScan').click();
  await deliver(page, 'windowsCleanupScan', {scanId:'source-fixture', categories:[{id:'user-temp',label:'User temporary files',
    group:'recommended', description:'', available:true, selectedByDefault:true, fileCount:3, bytes:1024, paths:[]}]});
  await page.locator('[data-cleanup-disclosure="category-user-temp"] > summary').click();
  const cleanupKey = 'cleanup:user-temp';
  await view(page, page.locator('#cleanupContent article ' + selector(cleanupKey)).first(), cleanupKey,
    catalog.topics[cleanupKey]?.length ? {} : {inline:'User temporary files'});
  await page.locator('.nav-button[data-view="repair"]').click();
  await view(page, page.locator('[data-screen="repair"] ' + selector('logs')), 'logs');
  await selectRepairSourceTab(page, 'diagnostics');
  stats.diagnosticSourceOpens = 0;
  for (const key of Object.keys(diagnosticSources)) {
    await view(page, page.locator('#repairDiagnostics ' + selector(key)), key);
    stats.diagnosticSourceOpens++;
  }
  await selectRepairSourceTab(page, 'repairs');
  for (const key of ['card:17', 'card:18', 'card:19']) {
    await view(page, page.locator('#repairChanges ' + selector(key)), key);
  }
}

async function verifyInterruptedLoad(browser) {
  let releaseRequest;
  const firstResponse = new Promise(resolve => { releaseRequest = resolve; });
  const fixture = await attachBrowser(browser, async (route, n) => {
    if (n === 1) {
      await firstResponse;
      await route.fulfill({status:503, body:''});
      return true;
    }
    return false;
  });
  const {page} = fixture;
  try {
    const first = page.locator('.command-catalog ' + selector('cards'));
    const second = page.locator('.command-catalog ' + selector('personal'));
    const pending = page.waitForRequest(request => new URL(request.url()).pathname === '/' + asset);
    await first.click();
    await pending;
    await page.keyboard.press('Escape');
    assert.ok(await page.locator('#optimizationSourceDialog').isHidden());
    releaseRequest();
    await page.waitForLoadState('networkidle');
    assert.ok(await page.locator('#optimizationSourceDialog').isHidden(), 'A late catalog response reopened the viewer');
    await view(page, second, 'personal', {closeButton:true});
    assert.equal(fixture.dataRequests.length, 2, 'Failed catalog did not retry once on reopen');
  } finally {
    releaseRequest();
    await fixture.context.close();
  }
}

async function verifyLegacyRejected(browser) {
  const legacy = {version:1,files:{shared:{name:'engine.ps1',text:'unrelated engine content'}},
    topics:{'card:18':[{file:'shared',line:1,label:'Run'}]}};
  const fixture = await attachBrowser(browser, async (route,n)=>{
    if (n > 1) return false;
    await route.fulfill({json:legacy}); return true;
  });
  try {
    const {page} = fixture;
    await page.locator('.nav-button[data-view="repair"]').click();
    await selectRepairSourceTab(page, 'repairs');
    await page.locator('#repairChanges '+selector('card:18')).click();
    await page.locator('#optimizationSourceRetry').waitFor();
    assert.equal(await page.locator('#optimizationSourceCode').textContent(),'');
    assert.ok(await page.locator('#optimizationSourcePanel').isHidden());
    await page.locator('#optimizationSourceRetry').click();
    await page.locator('#optimizationSourcePanel').waitFor();
    assert.match(await page.locator('#optimizationSourceCode').textContent(),/restorehealth/i);
    assert.deepEqual(fixture.errors,[]);
  } finally { await fixture.context.close(); }
}

async function verifySwitchedTopicAndUnknown(browser) {
  let release;
  const delayed = new Promise(resolve => { release = resolve; });
  const fixture = await attachBrowser(browser, async () => { await delayed; return false; });
  const { page } = fixture;
  try {
    const first = page.locator('.command-catalog ' + selector('cards'));
    const second = page.locator('.command-catalog ' + selector('personal'));
    const began = page.waitForRequest(request => new URL(request.url()).pathname === '/' + asset);
    await first.click();
    await began;
    await page.keyboard.press('Escape');
    await second.click();
    const sourceRequests = fixture.dataRequests.length;
    release();
    await page.locator('#optimizationSourcePanel').waitFor({ state:'visible' });
    const src = await page.locator('#optimizationSourceCode').textContent();
    assert.equal(src, fullPersonalSource(catalog.topics.personal), 'Stale first request replaced the current topic');
    assert.equal(fixture.dataRequests.length, sourceRequests);
    await page.keyboard.press('Escape');
    await page.evaluate(() => window.TaC9OptimizationSource.open('__missing_topic__', document.activeElement,
      {title:'<img src=x alt="Literal title">'}));
    assert.ok(await page.locator('#optimizationSourceStatus').isVisible());
    assert.ok(await page.locator('#optimizationSourcePanel').isHidden());
    assert.ok(!await page.locator('#optimizationSourceDialog img[src="x"]').count());
    assert.equal(await page.locator('#optimizationSourceCode').textContent(), '');
    await page.keyboard.press('Escape');
    assert.deepEqual(fixture.offsite, []);
    assert.deepEqual(fixture.errors, []);
  } finally {
    release();
    await fixture.context.close();
  }
}

async function verifyFullPersonalSource(browser) {
  const fixture = await attachBrowser(browser);
  try {
    const entries = catalog.topics.personal;
    const all = fullPersonalSource(entries);
    const digest = text => createHash('sha256').update(text,'utf8').digest('hex');
    assert.equal(new Set(entries.map(entry=>entry.id)).size,entries.length);
    for (const entry of entries) { assert.ok(entry.id,entry.label); assert.equal(digest(entry.text),entry.sha256.toLowerCase(),entry.label); }
    for (const marker of ['New-TaC9RpsRunnerFile','Invoke-TaC9RpsWorker','Add-TaC9RpsServiceStartupOperations','Invoke-TaC9PremiumPersonalDebloat','Invoke-TaC9PersonalRecommendedCleanup','cleanup-recommended-personal','uninstall-recommended','XboxCompatible','WindowsSearch','Restore','Apply']) assert.ok(all.toLowerCase().includes(marker.toLowerCase()),'Missing operation '+marker);
    const {page}=fixture;
    await page.evaluate(()=>Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async text=>{window.fixtureCopied=text;}}}));
    for (const origin of ['Optimization Suite','Personal Settings']) {
      if (origin==='Personal Settings') await openWorkspace(page,'personal');
      const trigger=origin==='Personal Settings'?page.locator('#workspaceSourceButton'):page.locator('.command-catalog '+selector('personal'));
      await trigger.focus(); await page.keyboard.press('Enter');
      const dialog=page.locator('#optimizationSourceDialog');
      const picker=dialog.getByRole('combobox',{name:'Source section'}), copy=dialog.getByRole('button',{name:'Copy source'});
      await picker.waitFor(); assert.equal(await picker.inputValue(),'all');
      assert.deepEqual(await picker.locator('option').allTextContents(),['All source',...entries.map(entry=>entry.label)]);
      assert.equal(await dialog.locator('#optimizationSourceCode').textContent(),all);
      await copy.focus(); await page.keyboard.press('Enter'); await dialog.getByText('Source copied.',{exact:true}).waitFor();
      assert.equal(await page.evaluate(()=>window.fixtureCopied),all);
      for (let i=0;i<entries.length;i++) {await picker.selectOption(String(i));assert.equal(await dialog.locator('#optimizationSourceCode').textContent(),entries[i].text);}
      await copy.click(); await dialog.getByText('Source copied.',{exact:true}).waitFor(); assert.equal(await page.evaluate(()=>window.fixtureCopied),entries.at(-1).text);
      if(origin==='Personal Settings') {
        await picker.selectOption('0');
        await page.evaluate(()=>{navigator.clipboard.writeText=async()=>{throw Error('blocked');};document.execCommand=()=>false;});
        await copy.click(); await dialog.getByText('Source selected. Press Ctrl+C to copy.',{exact:true}).waitFor();
        assert.equal(await page.evaluate(()=>window.getSelection().getRangeAt(0).cloneContents().textContent),entries[0].text);
      }
      await page.keyboard.press('Escape'); assert.ok(await trigger.evaluate(el=>el===document.activeElement));
    }
    assert.equal(fixture.dataRequests.length,1);assert.deepEqual(fixture.errors,[]);assert.deepEqual(fixture.offsite,[]);
    assert.ok(await page.evaluate(()=>window.testNativeMessages.every(m=>!['run','license','openUrl','openExternal'].includes(m.action))));
    const receipt={passed:true,ui,entries:entries.length,sourceBytes:Buffer.byteLength(all,'utf8'),sha256:digest(all),entryPoints:['Optimization Suite','Personal Settings'],keyboard:true,copyAll:true,copySection:true,manualCopyFallback:true,sections:entries.map(({id,label,text})=>({id,label,bytes:Buffer.byteLength(text,'utf8'),sha256:digest(text)}))};
    fs.mkdirSync(resultsDir,{recursive:true});fs.writeFileSync(path.join(resultsDir,'personal-source.json'),JSON.stringify(receipt,null,2));
    console.log(JSON.stringify({passed:true,sections:receipt.entries,bytes:receipt.sourceBytes,sha256:receipt.sha256}));
  } finally {await fixture.context.close();}
}

(async () => {
  if (!process.argv.includes('--personal-source')) checkCatalog();
  const executablePath = process.env.TAC9_TEST_BROWSER || 'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe';
  const browser = await chromium.launch({ headless:true, executablePath });
  try {
    if(process.argv.includes('--personal-source')) return await verifyFullPersonalSource(browser);
    if(process.argv.includes('--source-loading')) {
      await verifyInterruptedLoad(browser);
      await verifyLegacyRejected(browser);
      await verifySwitchedTopicAndUnknown(browser);
      console.log('PASS interrupted, stale and failed catalog recovery');
      return;
    }
    const {page, dataRequests, offsite, errors} = await attachBrowser(browser);
    await verifyPersonalRegistryRows(page);
    assert.equal(dataRequests.length, 0, 'Viewing an individual row fetched the category catalog');
    await verifyMainAndCards(page);
    await verifyOtherWorkspaces(page);
    assert.equal(dataRequests.length, 1, 'Catalog should be cached after first use');
    assert.deepEqual(offsite, []);
    assert.deepEqual(errors, []);
    const mutations = await page.evaluate(() => window.testNativeMessages.filter(m => ['run','license','openUrl','openExternal'].includes(m.action)));
    assert.deepEqual(mutations, []);
    await verifyInterruptedLoad(browser);
    await verifyLegacyRejected(browser);
    await verifySwitchedTopicAndUnknown(browser);
    const report = { passed:true, ui, ...stats, catalogRequests:dataRequests.length, externalRequests:offsite.length, nativeMutations:mutations.length };
    fs.mkdirSync(resultsDir, {recursive:true});
    fs.writeFileSync(path.join(resultsDir, 'results.json'), JSON.stringify(report, null, 2));
    console.log(JSON.stringify(report));
  } finally { await browser.close(); }
})().catch(err => { console.error(err); process.exitCode = 1; });
