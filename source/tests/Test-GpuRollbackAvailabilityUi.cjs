const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const ui = path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
const output = path.resolve(__dirname, '../test-artifacts/gpu-rollback-availability');
let checks = 0;
function check(ok, message) { assert(ok, message); checks++; }

(async () => {
  fs.mkdirSync(output, {recursive:true});
  const browser = await chromium.launch({headless:true, executablePath:'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe'});
  try {
    const page = await browser.newPage({viewport:{width:1600,height:1000}});
    const errors = []; page.on('pageerror', error => errors.push(error.message));
    // Capture native requests without giving this browser any native execution capability.
    await page.addInitScript(() => {
      window.testNativeMessages = []; window.chrome = window.chrome || {};
      window.chrome.webview = {postMessage: message => window.testNativeMessages.push(message), addEventListener:()=>{}};
    });
    await page.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.origin !== 'http://tac9.test') return route.abort();
      const file = path.resolve(ui, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
      if (!file.startsWith(ui+path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return route.fulfill({status:404,body:''});
      let body = fs.readFileSync(file);
      if (file === path.join(ui, 'index.html')) body = body.toString()
        .replace('const nativeRuntime = false;', 'const nativeRuntime = true;')
        .replace('<script type="module" src="./visual-preview.js"></script>', '')
        .replace('<link rel="stylesheet" href="./visual-preview.css">', '');
      const mime = {'.html':'text/html','.js':'text/javascript','.css':'text/css','.json':'application/json','.png':'image/png','.webp':'image/webp','.svg':'image/svg+xml','.ttf':'font/ttf','.woff2':'font/woff2'};
      return route.fulfill({contentType:mime[path.extname(file)] || 'application/octet-stream',body});
    });
    await page.goto('http://tac9.test/');
    await page.waitForFunction(() => window.TaC9Workspace);
    await page.addStyleTag({content:'#bootSplash {display:none!important}'});
    await page.evaluate(() => document.body.classList.remove('booting'));
    await page.locator('[data-view="gpu"]').click();
    const rollback = page.locator('#gpuRollbackButton');
    const send = data => page.evaluate(value => window.TaC9Workspace.handleQuery({key:'gpuState',success:true,data:value}), data);
    const badgeText = () => page.locator('#gpuRollbackVersion').evaluate(el => el.querySelector('.tac9-title-svg') ? el.getAttribute('aria-label') : el.textContent.trim());
    const sameReason = 'The saved driver is already installed. No different previous driver is available.';

    await send({currentDriver:'621.01',previousDriver:'',canRollback:false});
    check(await rollback.isDisabled(), 'No previous record disables rollback');
    check(await badgeText() === 'No backup', 'Missing backup is labeled clearly');

    await send({currentDriver:'621.01',previousDriver:'621.01',canRollback:false,rollbackStatus:'AlreadyInstalled',rollbackReason:sameReason});
    check(await rollback.isDisabled(), 'Backend same-driver state disables rollback');
    check(await badgeText() === 'Already installed', 'Same-driver record does not look like a rollback version');
    check(await page.locator('#gpuRollbackDescription').innerText() === sameReason, 'The reason is visible in the card');
    check(await rollback.getAttribute('title') === sameReason, 'The tooltip explains the unavailable rollback');
    await rollback.evaluate(el => el.click());
    check(await page.locator('#confirmOverlay').isHidden(), 'Disabled same-driver card cannot open a confirmation');

    for (const [currentDriver, previousDriver] of [
      ['621.01','621.01'],
      ['32.0.16.2101','621.01'],
      ['621.01','32.0.16.2101'],
      ['32.0.16.100','601.00'],
      ['31.0.15.5176','551.76']
    ]) {
      await send({currentDriver,previousDriver,canRollback:true});
      check(await rollback.isDisabled(), `Defensive same-driver check blocks ${currentDriver} / ${previousDriver}`);
      check(await badgeText() === 'Already installed', `Same-driver formats have a clear badge: ${currentDriver}`);
    }

    await send({currentDriver:'621.01',previousDriver:'617.42',canRollback:true,rollbackStatus:'Available'});
    check(await rollback.isEnabled(), 'A genuine previous version stays available');
    check(await badgeText() === '617.42', 'The previous version is displayed when it differs');
    check((await page.locator('#gpuRollbackDescription').innerText()).includes('NVCleanstall and DDU'), 'Normal rollback description is restored after a new state');
    await rollback.click();
    check((await page.locator('#confirmOverlay').innerText()).includes('previous driver'), 'Available rollback retains its confirmation');
    await page.locator('#confirmCancel').click();

    await send({currentDriver:'621.01',previousDriver:'617.42',canRollback:false,rollbackReason:'The saved backup belongs to another GPU.'});
    check(await rollback.isDisabled(), 'A different version cannot bypass backend backup validation');
    check(await badgeText() === 'Unavailable', 'Invalid backup does not display an actionable version badge');
    check(await rollback.getAttribute('title') === 'The saved backup belongs to another GPU.', 'Backend validation reason is retained');
    await send({currentDriver:'621.01',previousDriver:'',canRollback:false,rollbackStatus:'Unavailable',rollbackReason:'The saved previous-driver record could not be verified.'});
    check(await rollback.isDisabled(), 'Backend-rejected record with a cleared version stays disabled');
    check(await badgeText() === 'Unavailable', 'A failed record verification is not mislabeled as a missing backup');
    check(await rollback.getAttribute('title') === 'The saved previous-driver record could not be verified.', 'Verification failure reason survives the cleared previous version');
    await send({currentDriver:'621.01',previousDriver:'',canRollback:true});
    check(await rollback.isDisabled(), 'Missing previous version cannot be made actionable by a stale availability flag');
    await send({currentDriver:'Unknown',previousDriver:'617.42',canRollback:true});
    check(await rollback.isEnabled(), 'Unknown current version is left to backend eligibility, not guessed equal');

    await send({currentDriver:'621.01',previousDriver:'621.01',canRollback:false,rollbackStatus:'AlreadyInstalled',rollbackReason:sameReason});
    for (const width of [1600,1280,760]) {
      await page.setViewportSize({width,height:width===1600?1000:760});
      await rollback.scrollIntoViewIfNeeded();
      const geometry = await rollback.evaluate(el => {const r=el.getBoundingClientRect(); return {left:r.left,right:r.right,client:el.clientWidth,scroll:el.scrollWidth};});
      check(geometry.left >= 0 && geometry.right <= width+1 && geometry.scroll <= geometry.client+1, `Already-installed card fits ${width}px`);
      await page.screenshot({path:path.join(output,`already-installed-${width}.png`)});
    }
    check(await page.evaluate(() => !testNativeMessages.some(message => {const data=typeof message==='string'?JSON.parse(message):message; return data.action==='run';})), 'The test never requests a native GPU operation');
    check(errors.length === 0, 'No page errors: ' + errors.join('; '));
    fs.writeFileSync(path.join(output,'result.json'),JSON.stringify({passed:true,checks},null,2));
    console.log(`PASS: ${checks} GPU rollback availability browser checks; no native GPU actions.`);
  } finally { await browser.close(); }
})().catch(error => {console.error(error);process.exitCode=1;});
