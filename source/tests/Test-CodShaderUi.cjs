const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const ui = process.env.TAC9_UI_ROOT
  ? path.resolve(process.env.TAC9_UI_ROOT)
  : path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
const output = process.env.TAC9_UI_TEST_OUTPUT
  ? path.resolve(process.env.TAC9_UI_TEST_OUTPUT)
  : path.resolve(__dirname, '../test-artifacts/cod-shader-ui');
const mime = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml', '.webp': 'image/webp', '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.json': 'application/json', '.glb': 'model/gltf-binary' };
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
function equal(actual, expected, message) { assert.deepEqual(actual, expected, message); checks++; }

(async () => {
  fs.mkdirSync(output, { recursive: true });
  const browser = await chromium.launch({
    headless: true,
    executablePath: 'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe'
  });
  try {
    const page = await browser.newPage({ viewport: { width: 1600, height: 1000 }, serviceWorkers: 'block' });
    const errors = [];
    const blockedExternalRequests = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      window.testMessages = [];
      const receivers = [];
      window.chrome = window.chrome || {};
      window.chrome.webview = {
        postMessage: message => window.testMessages.push(typeof message === 'string' ? JSON.parse(message) : message),
        addEventListener: (name, callback) => { if (name === 'message') receivers.push(callback); }
      };
      window.testDeliver = message => receivers.forEach(callback => callback({ data: message }));
    });
    await page.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.origin !== 'http://tac9.test') {
        blockedExternalRequests.push(url.origin + url.pathname);
        return route.abort();
      }
      const file = path.resolve(ui, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
      if (!file.startsWith(ui + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
        return route.fulfill({ status: 404, body: '' });
      }
      let body = fs.readFileSync(file);
      if (file === path.join(ui, 'index.html')) {
        body = body.toString()
          .replace('const nativeRuntime = false;', 'const nativeRuntime = true;')
          .replace('<script type="module" src="./visual-preview.js"></script>', '')
          .replace('<link rel="stylesheet" href="./visual-preview.css">', '');
      }
      return route.fulfill({ contentType: mime[path.extname(file)] || 'application/octet-stream', body });
    });
    await page.goto('http://tac9.test/');
    await page.waitForFunction(() => window.TaC9Workspace && window.TaC9Native);
    await page.addStyleTag({ content: '#bootSplash {display:none !important;}' });
    await page.evaluate(() => document.body.classList.remove('booting'));

    const correctedPath = 'D:\\Games\\Call of Duty\\_retail_\\cod25\\shadercache';
    const fixture = {
      profile: 'bops7', profileName: 'BOPS7', store: 'battlenet', storeName: 'Battle.net',
      playerRoot: 'C:\\Users\\Fixture\\AppData\\Local\\Activision\\Call of Duty\\players',
      shaderCachePath: correctedPath, gameDetected: true, playerRootExists: true,
      configFiles: [{ name: 's.1.0.cod25.txt0', state: 'Different' }, { name: 's.1.0.cod25.txt1', state: 'Different' }],
      configFileCount: 2, installedConfigFileCount: 0, installed: false,
      shaderCacheExists: true, shaderFileCount: 17, shaderBytes: 114294784,
      backupAvailable: true, workerCount: 7, cpuSummary: 'Fixture CPU: 8 physical cores. Worker count: 7.'
    };
    const deliver = message => page.evaluate(message => window.testDeliver(message), message);
    const load = data => deliver({ type: 'query', key: 'codState', success: true, data });
    const queries = () => page.evaluate(() => window.testMessages.filter(message => message.action === 'query' && message.key === 'codState'));
    const runs = () => page.evaluate(() => window.testMessages.filter(message => message.action === 'run'));
    // Animated labels contain duplicate SVG text layers; read their canonical label.
    const label = selector => page.locator(selector).evaluate(element => element.dataset.tac9TitleValue || element.textContent);

    await page.locator('[data-view="installer"]').click();
    equal(await page.locator('[data-cod-profile].active').getAttribute('data-cod-profile'), 'mw4-retail', 'Current MW4 is selected by default');
    equal(await page.locator('[data-cod-profile="mw4"]').count(), 0, 'The MW4 Beta button has been removed');
    equal(await page.locator('[data-cod-profile]').count(), 2, 'Only BO7 and current MW4 profile selectors remain');
    await page.locator('#codProfileBops7').click();
    equal((await queries()).at(-1).payload, { profile: 'bops7', store: 'battlenet', shaderCachePath: '' }, 'BO7 must query its own Battle.net profile');
    await load(fixture);
    equal(await page.locator('#codShaderPath').inputValue(), correctedPath, 'Native-resolved _retail_ cache path must appear unchanged');
    equal(await label('#codShaderStatus'), '17 files', 'Existing cache must display the native file count');
    check((await page.locator('#codShaderDetail').innerText()).includes('17 recognized files'), 'Existing cache detail must report recognized files');
    equal(await page.locator('#codWorkerDetail').innerText(), fixture.cpuSummary, 'Fixture CPU summary must render');
    check(await page.locator('#codApplyButton').isEnabled(), 'Valid worker count 7 and detected game must enable installation');
    await page.screenshot({ path: path.join(output, 'bo7-battlenet-cache-found.png') });

    await page.locator('#codRefreshButton').click();
    equal((await queries()).at(-1).payload, { profile: 'bops7', store: 'battlenet', shaderCachePath: correctedPath }, 'Refresh must preserve the resolved cache path');
    await load(fixture);
    await page.locator('#codApplyButton').click();
    check(await page.locator('#confirmOverlay').isVisible(), 'Installation must present confirmation');
    check((await page.locator('#confirmMessage').innerText()).includes('Both player files'), 'BO7 confirmation must describe both player files');
    equal((await runs()).length, 0, 'Opening confirmation must not send an operation');
    await page.locator('#confirmAccept').click();
    const sent = (await runs()).at(-1);
    equal(sent.key, 'cod', 'Confirmed installation must use the COD operation');
    equal(sent.payload, { profile: 'bops7', store: 'battlenet', shaderCachePath: correctedPath }, 'Confirmed installation must preserve the corrected _retail_ path');
    await deliver({ type: 'operation', key: 'cod', done: true, success: true, value: 100, title: 'Complete', description: 'Fixture only.' });
    await deliver({ type: 'operationResult', key: 'cod', success: true, data: {}, message: 'Fixture only.' });
    await page.locator('#operationClose').click();

    await load({ ...fixture, shaderCacheExists: false, shaderFileCount: 0, shaderBytes: 0 });
    equal(await label('#codShaderStatus'), 'Folder not found', 'Missing cache must report an absent folder');
    check(await page.locator('#codShaderStatus').evaluate(element => element.classList.contains('pending')), 'Missing cache must not show a verified cache status');
    const missingDetail = await page.locator('#codShaderDetail').innerText();
    check(missingDetail.includes('No shader-cache folder was found at the selected path.'), 'Missing-cache detail must explain the actual observation');
    check(missingDetail.includes('check the game location'), 'Missing-cache detail must offer a location check');
    check(!/cache clear|already clear|cache (?:is|was|has been) clear/i.test(await page.locator('#codShaderStep').innerText()), 'Missing cache must not claim that clearing succeeded');
    equal(await page.locator('#codShaderPath').inputValue(), correctedPath, 'Missing cache must keep the selected path visible');
    await page.screenshot({ path: path.join(output, 'bo7-battlenet-cache-missing.png') });

    await page.locator('#codStoreXbox').click();
    equal((await queries()).at(-1).payload, { profile: 'bops7', store: 'xbox', shaderCachePath: '' }, 'Xbox switch must query BO7/Xbox without the Battle.net cache path');
    const xboxPath = 'D:\\XboxGames\\Call of Duty\\Content\\cod25\\shadercache';
    await load({ ...fixture, store: 'xbox', storeName: 'Xbox App', shaderCachePath: xboxPath, shaderFileCount: 6 });
    equal(await page.locator('#codShaderPath').inputValue(), xboxPath, 'Xbox native path must replace the previous Battle.net path');
    equal(await label('#codShaderStatus'), '6 files', 'Xbox cache count must come from its own response');
    await page.locator('#codProfileMw4Retail').click();
    equal((await queries()).at(-1).payload, { profile: 'mw4-retail', store: 'xbox', shaderCachePath: '' }, 'MW4 switch must query MW4/Xbox without the BO7 path');
    await page.locator('#codStoreBattleNet').click();
    equal((await queries()).at(-1).payload, { profile: 'mw4-retail', store: 'battlenet', shaderCachePath: '' }, 'MW4 Battle.net must retain its distinct profile');
    check(await page.locator('#codStoreSteam').isVisible(), 'MW4 exposes its supported Steam option');
    const retailPaths = {
      battlenet: 'D:\\Games\\Call of Duty\\_retail_\\cod26\\shadercache',
      steam: 'D:\\SteamLibrary\\steamapps\\common\\Call of Duty HQ\\cod26\\shadercache',
      xbox: 'D:\\XboxGames\\Call of Duty\\Content\\cod26\\shadercache'
    };
    for (const [store, shaderCachePath] of Object.entries(retailPaths)) {
      await page.locator(`[data-cod-store="${store}"]`).click();
      equal((await queries()).at(-1).payload, { profile: 'mw4-retail', store, shaderCachePath: '' }, `MW4 ${store} clears the previous launcher's shader path`);
      const retail = {
        ...fixture, profile: 'mw4-retail', profileName: 'MW4', store, storeName: store,
        shaderCachePath, targetConfigExists: true, configOnly: false,
        shaderCleanupSupported: true, shaderCleanupOptional: true, shaderCleanupAvailable: true,
        shaderCleanupSkipReason: '', configFiles: [{ name: 's.1.0.cod26.txt', state: 'Different' }],
        configFileCount: 1, shaderFileCount: 4
      };
      await load(retail);
      equal(await page.locator('#codShaderPath').inputValue(), shaderCachePath, `MW4 ${store} renders its own native cod26 path`);
      equal(await label('#codShaderStatus'), '4 files', `MW4 ${store} reports the actual detected cache count`);
      check((await page.locator('#codPlayerDetail').innerText()).includes('s.1.0.cod26.txt'), `MW4 ${store} names the supplied current config`);
      check(!(await page.locator('#codPlayerDetail').innerText()).includes('s.1.1.bt.cod26.txt'), `MW4 ${store} does not present the old beta filename`);
      check(await page.locator('#codApplyButton').isEnabled(), `MW4 ${store} existing config and CPU allow installation`);
      await load({ ...retail, profile: 'mw4', playerRoot: fixture.playerRoot.replace(/players$/, 'playersBeta'), shaderCachePath: 'D:\\Call of Duty\\_beta_\\cod26\\shadercache', shaderFileCount: 99 });
      equal(await page.locator('[data-cod-profile].active').getAttribute('data-cod-profile'), 'mw4-retail', `MW4 ${store} ignores a late removed-beta response`);
      equal(await page.locator('#codShaderPath').inputValue(), shaderCachePath, `MW4 ${store} late beta response cannot overwrite the current path`);
      equal(await label('#codShaderStatus'), '4 files', `MW4 ${store} late beta response cannot overwrite the current cache count`);
      await load({ ...fixture, store });
      equal(await page.locator('#codShaderPath').inputValue(), shaderCachePath, `MW4 ${store} ignores a late BO7 response`);
      await page.locator('#codRefreshButton').click();
      equal((await queries()).at(-1).payload, { profile: 'mw4-retail', store, shaderCachePath }, `MW4 ${store} refresh retains only its current cod26 path`);
      await load(retail);
      await page.locator('#codApplyButton').click();
      const confirmation = await page.locator('#confirmMessage').innerText();
      check(confirmation.includes('s.1.0.cod26.txt') && confirmation.includes('hardware metadata'), `MW4 ${store} confirmation identifies the current file and preservation behavior`);
      check(confirmation.includes('cleanup is skipped') && !confirmation.includes('Both player files'), `MW4 ${store} confirmation explains optional cache cleanup for one config`);
      await page.locator('#confirmCancel').click();
      await load({ ...retail, shaderCacheExists: false, shaderFileCount: 0, shaderBytes: 0 });
      equal(await label('#codShaderStatus'), 'Cleanup skipped', `MW4 ${store} absent cache is shown as skipped`);
      check(await page.locator('#codApplyButton').isEnabled(), `MW4 ${store} absent optional cache does not block config install`);
      check(!/already clear|cache (?:is|was|has been) clear/i.test(await page.locator('#codShaderStep').innerText()), `MW4 ${store} absent cache never claims completed cleanup`);
      await load({ ...retail, shaderCachePath: '', gameDetected: false, shaderCacheExists: false, shaderFileCount: 0, shaderBytes: 0, shaderCleanupAvailable: false });
      check(await page.locator('#codApplyButton').isEnabled(), `MW4 ${store} missing optional install/cache path still permits config install`);
      await load({ ...retail, targetConfigExists: false });
      check(await page.locator('#codApplyButton').isDisabled(), `MW4 ${store} missing target config blocks install even when cache exists`);
      check((await page.locator('#codPlayerDetail').innerText()).includes('Launch MW4 once'), `MW4 ${store} missing config shows the required next step`);
    }
    equal((await runs()).length, 1, 'Profile and platform switching must not send additional operations');
    equal(errors, [], 'No browser script errors');
    const result = { checks, uiRoot: ui, errors, nativeActionsWereMocked: true, externalRequestsWereBlocked: true, blockedExternalRequests, correctedPath, applyPayload: sent.payload, queries: await queries() };
    fs.writeFileSync(path.join(output, 'results.json'), JSON.stringify(result, null, 2));
    console.log(`PASS: ${checks} COD shader UI checks. Native actions were mocked and external requests blocked. Screenshots: ${output}`);
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
