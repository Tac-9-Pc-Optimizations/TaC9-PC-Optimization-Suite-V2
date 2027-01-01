const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { chromium } = require('playwright');
const project = path.resolve(__dirname, '..');
const localUi = path.join(project, 'design-mockups/tac9-blender-ui-test');
const ui = process.env.TAC9_UI_ROOT || (fs.existsSync(localUi) ? localUi : path.resolve(project, '../../design-mockups/tac9-blender-ui-test'));
const output = path.join(project, 'test-artifacts/language-selection');
const fixture = process.env.TAC9_I18N_FIXTURE === '1';
const source = JSON.parse(fs.readFileSync(path.join(output, 'english-catalog.json'), 'utf8'));
let checks = 0;
function check(value, description) { assert(value, description); checks++; }
const sandbox = { window: {} };
if (fixture) {
  sandbox.window.TaC9LanguageCatalogs = {};
  for (const code of ['es','pt','fr','de','ar']) sandbox.window.TaC9LanguageCatalogs[code] = Object.fromEntries(source.map(key => [key, code === 'ar' ? 'اختبار ' + key : code + ': ' + key]));
  if (fs.existsSync(path.join(output,'ar.json'))) sandbox.window.TaC9LanguageCatalogs.ar = JSON.parse(fs.readFileSync(path.join(output,'ar.json'),'utf8'));
} else vm.runInNewContext(fs.readFileSync(path.join(ui, 'assets/suite-languages.js'), 'utf8'), sandbox);
const catalogs = sandbox.window.TaC9LanguageCatalogs;
for (const code of ['es','pt','fr','de','ar']) {
  const catalog = catalogs[code];
  check(!!catalog, code + ' catalog packaged');
  for (const key of source) {
    check(typeof catalog[key] === 'string' && !!catalog[key], code + ' entry: ' + key);
    assert.deepEqual((key.match(/\{\d+\}/g) || []).sort(), (catalog[key].match(/\{\d+\}/g) || []).sort()); checks++;
  }
}
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.ttf':'font/ttf', '.json':'application/json' };
(async () => {
  fs.mkdirSync(output, { recursive: true });
  const browser = await chromium.launch({ headless:true, executablePath:process.env.TAC9_BROWSER_PATH || 'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe' });
  try {
    const context = await browser.newContext({ viewport: { width:1600,height:1000 } });
    const page = await context.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      window.testMessages = [];
      const receivers = [];
      window.chrome = window.chrome || {};
      window.chrome.webview = { postMessage:message => window.testMessages.push(typeof message === 'string' ? JSON.parse(message) : message), addEventListener:(event,fn) => { if (event === 'message') receivers.push(fn); } };
      window.testDeliver = message => receivers.forEach(fn => fn({ data:message }));
    });
    await context.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.origin !== 'http://tac9.test') return route.abort();
      if (url.pathname.endsWith('/suite-languages.js') && fixture) return route.fulfill({ contentType:'text/javascript', body:'window.TaC9LanguageCatalogs=' + JSON.stringify(catalogs) + ';' });
      const file = path.resolve(ui, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
      if (!file.startsWith(ui + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return route.fulfill({ status:404, body:'' });
      let body = fs.readFileSync(file);
      if (file === path.join(ui,'index.html')) body = body.toString().replace('const nativeRuntime = false;', 'const nativeRuntime = true;').replace('<script type="module" src="./visual-preview.js"></script>', '').replace('<link rel="stylesheet" href="./visual-preview.css">', '');
      return route.fulfill({ contentType:mime[path.extname(file)] || 'application/octet-stream', body });
    });
    async function ready() {
      await page.waitForFunction(() => window.TaC9I18n && window.TaC9Workspace && window.TaC9Native);
      await page.addStyleTag({ content: '#bootSplash {display:none !important;}' });
      await page.evaluate(() => document.body.classList.remove('booting'));
      await page.waitForTimeout(250);
    }
    await page.goto('http://tac9.test/'); await ready();
    check(await page.locator('.view.active').getAttribute('data-screen') === 'home', 'The full Suite opens on Home');
    await page.locator('.nav-button[data-view="suite"]').click();
    check(await page.locator('#suiteLanguage option').count() === 6, 'Six language choices survive title rendering');
    const label = page.locator('[data-workspace="personal"] .action-copy > strong').first();
    const sourceLabel = 'TaC9 Personal Settings';
    for (const code of ['es','pt','fr','de','ar','en']) {
      await page.selectOption('#suiteLanguage',code);
      await page.waitForTimeout(150);
      check(await page.locator('html').getAttribute('lang') === code, 'Document language ' + code);
      check(await page.locator('html').getAttribute('dir') === (code === 'ar' ? 'rtl' : 'ltr'), 'Direction ' + code);
      const positions = await page.evaluate(() => ({ sidebar:document.querySelector('.sidebar').getBoundingClientRect().x, main:document.querySelector('main').getBoundingClientRect().x, command:document.querySelector('.command-panel').getBoundingClientRect().x, scan:document.querySelector('.score-copy').getBoundingClientRect().x }));
      check(positions.sidebar < positions.main && positions.command < positions.scan, 'Original sidebar and card positions preserved ' + code);
      check(await label.getAttribute('aria-label') === (code === 'en' ? sourceLabel : catalogs[code][sourceLabel]), 'Title translated from original ' + code);
      check(await page.evaluate(() => localStorage.getItem('tac9.suite.language')) === code, 'Saved language ' + code);
      check(await page.evaluate(() => window.TaC9I18n.t('PCI\\VEN_10DE&DEV_2684')) === 'PCI\\VEN_10DE&DEV_2684', 'Hardware identifier unchanged ' + code);
      if (code !== 'en') {
        for (const warning of [
          'Reading saved choices',
          'Choose Enable or Disable',
          'Enable Windows Search indexing?',
          'Do you play VALORANT?',
          'Do you use Xbox or Game Pass?',
          'What this does',
          'Run Recommended Debloat?',
          'Run Recommended Cleanup?',
          'TaC9 verifies its settings backup first. It continues even if Windows cannot confirm a new restore point.',
          'After Windows finishes, you can choose Recommended Debloat and Recommended Cleanup separately. Neither runs without your approval.',
          'Restore cannot recover saved folder views or deleted Recall history.',
          'Retry',
          'Personal Settings returned an incomplete response.',
          'Personal Settings could not be loaded.',
          'On supported editions of Windows, turn off Recall snapshot saving by policy and keep the optional feature installed. Also turn off minimize, maximize and taskbar animations. Restore can return the previous policy. Windows deletes existing Recall history when the policy takes effect.',
          '“Yes” enables supported Vanguard protections. “No” turns off the Windows hypervisor, VBS and Memory Integrity after restart where allowed. This reduces protection and may stop virtual machines and WSL2. BIOS/UEFI settings stay unchanged.',
          'Enable supported Vanguard protections, including Memory Integrity and virtualization-based security where compatible. Allow required services to start. Restart and run VALORANT Checker to verify.',
          'Choosing No turns off the Windows hypervisor, virtualization-based security (VBS) and Memory Integrity after restart where allowed. This reduces protection and can prevent virtual machines and WSL2 from starting. BIOS/UEFI settings stay unchanged.',
          'Apply settings and turn off Windows virtualization and Memory Integrity?',
          'Windows Security keeps your Microsoft Defender sample submission setting.',
          'Disable printing services. Set Downloaded Maps Manager (MapsBroker) to Manual where present. Windows Search follows your choice above.',
          'BIOS virtualization, Secure Boot and TPM are not changed.',
          'Locked or managed settings are skipped.'
        ]) check(await page.evaluate(value => window.TaC9I18n.t(value), warning) !== warning, 'Personal Settings translated ' + code + ' ' + warning);
      }
      check(await page.locator('.nav-button[data-view="repair"] .suite-localized-wordmark').isVisible() === (code !== 'en'), 'Navigation translated ' + code);
      if (code !== 'en') check((await page.locator('.nav-button[data-view="repair"] .suite-localized-wordmark > svg').boundingBox()).width > 65, 'Navigation title remains readable ' + code);
    }
    await page.selectOption('#suiteLanguage','es');
    await page.reload(); await ready();
    check(await page.locator('#suiteLanguage').inputValue() === 'es', 'Language survives reload');
    await page.locator('[data-workspace="personal"]').first().click();
    await page.evaluate(() => window.testDeliver({ type:'query',key:'windowsPersonal',success:true,data:{ windowsSearch:'Enable',valorant:null,securityEdition:false,backupAvailable:false } }));
    await page.waitForTimeout(200);
    const answer = (name, value) => page.locator(`input[type="radio"][name="${name}"][value="${value}"]`);
    check(await page.locator('#planChoices input[type="radio"]:visible').count() === 6 && await page.locator('#planChoices input:checked').count() === 0, 'Translated questions leave all three answers open');
    check(await answer('reviewedPersonalSearch','Enable').inputValue() === 'Enable', 'Search action value stays English');
    const notice = page.locator('#planValorantNotice');
    check(await notice.isVisible() && (await notice.innerText()).includes('«No» desactiva el hipervisor'), 'No consequences are visible before a choice in Spanish');
    await answer('reviewedPersonalSearch','Disable').check();
    await answer('personalXbox','no').check();
    check(await page.locator('#personalApply').isDisabled(), 'Two answers do not authorize a translated Apply');
    await answer('personalValorant','no').check();
    await page.waitForTimeout(150);
    const offHint = await page.locator('#planValorantHint').textContent();
    check(offHint.includes('Si eliges No, se desactivarán el hipervisor') && (await notice.innerText()) === offHint, 'Visible and expanded Spanish warnings agree');
    await page.locator('#personalApply').click();
    await page.waitForTimeout(150);
    const offConfirmation = await page.locator('#confirmMessage').innerText();
    check((await page.locator('#confirmTitle').innerText()).includes('desactivar la virtualización de Windows'), 'Spanish title identifies the security change');
    check(offConfirmation.includes(offHint) && offConfirmation.includes('reduce la protección') && offConfirmation.includes('WSL2') && offConfirmation.includes('BIOS/UEFI'), 'No confirms risks and firmware scope in Spanish');
    check(offConfirmation.includes('conserva la configuración de envío de muestras de Microsoft Defender'), 'No keeps Defender sample submission unchanged');
    check(await page.locator('#confirmCancel').evaluate(el => el === document.activeElement), 'No confirmation starts with focus on Cancel');
    await page.locator('#confirmCancel').click();
    check(!(await page.evaluate(() => window.testMessages.some(m => m.action === 'run' && m.key === 'windowsApplyPersonal'))), 'Cancel cannot start Personal Settings');
    await answer('personalValorant','yes').check();
    await page.locator('#personalApply').click();
    check(await page.locator('#confirmOverlay').isVisible(), 'Translated apply still opens confirmation');
    await page.waitForTimeout(150);
    const translatedConfirmation = await page.locator('#confirmMessage').innerText();
    check(translatedConfirmation.includes('conserva la configuración de envío de muestras de Microsoft Defender'), 'Defender sample submission stays unchanged in Spanish confirmation');
    check(translatedConfirmation.includes('Activa los ajustes compatibles de Vanguard') && translatedConfirmation.includes('vuelve a comprobar el equipo'), 'VALORANT consent explains the enabled settings and follow-up in Spanish');
    check(translatedConfirmation.includes('guardado de instantáneas de Recall') && translatedConfirmation.includes('mantiene instalada la característica opcional') && translatedConfirmation.includes('puede borrar el historial de Recall'), 'Translated consent explains policy-only Recall, feature retention and possible loss of history');
    check(translatedConfirmation.includes('Se desactivarán la impresión, la hibernación e IPv6.'), 'Printing and network warnings retained in translated confirmation');
    check(translatedConfirmation.includes('punto de restauración de Windows') && translatedConfirmation.includes('Restaurar no recupera las vistas de carpetas guardadas'), 'Spanish confirmation explains the restore point and its limits');
    check(translatedConfirmation.includes('elegir por separado la desinstalación recomendada y la limpieza recomendada') && translatedConfirmation.includes('Ninguna se ejecutará sin tu autorización.'), 'Spanish confirmation requires separate consent before app or file removal');
    await page.locator('#confirmAccept').click();
    const run = await page.evaluate(() => window.testMessages.filter(message => message.action === 'run').at(-1));
    check(run.key === 'windowsApplyPersonal', 'Correct native operation after translation');
    assert.deepEqual(run.payload, { valorant:true,windowsVirtualizationOff:false,windowsSearch:'Disable',xboxCompatible:false,confirmRecommendedMaintenance:false }); checks++;
    await page.evaluate(() => {
      window.testDeliver({ type:'operation',key:'windowsApplyPersonal',done:true,success:true,value:100,title:'Complete',description:'Fixture only.' });
      window.testDeliver({ type:'operationResult',key:'windowsApplyPersonal',success:true,message:'Fixture only.',data:{} });
    });
    await page.reload(); await ready();
    await page.locator('.nav-button[data-view="health"]').click();
    const health = page.frameLocator('#healthCenterFrame');
    await health.locator('html[lang="es"]').waitFor();
    await page.selectOption('#suiteLanguage','ar');
    await health.locator('html[lang="ar"][dir="rtl"]').waitFor();
    check(true, 'Health iframe updates live with selected language');
    await page.locator('.nav-button[data-view="suite"]').click();
    await page.waitForTimeout(300);
    await page.screenshot({ path:path.join(output, fixture ? 'fixture-arabic.png' : 'arabic-desktop.png') });
    await page.setViewportSize({ width:1100,height:780 });
    await page.selectOption('#suiteLanguage','de');
    await page.waitForTimeout(300);
    const layout = await page.evaluate(() => {
      const names = ['#suiteLanguage','#licenseButton','#globalUpdateButton','.window-actions'];
      const boxes = names.flatMap(name => {
        const rect = document.querySelector(name).getBoundingClientRect();
        if (name === '#licenseButton' && !rect.width && !rect.height) return []; // Hidden in the free edition.
        return [{ name,left:rect.left,right:rect.right,top:rect.top,bottom:rect.bottom }];
      });
      return { boxes,width:innerWidth,overflow:document.documentElement.scrollWidth > innerWidth };
    });
    check(!layout.overflow, 'No page horizontal overflow at small window');
    layout.boxes.forEach((box,index) => {
      check(box.left >= 0 && box.right <= layout.width + 1, 'Visible title control ' + box.name);
      if (index) check(layout.boxes[index-1].right <= box.left + 1, 'No overlapping title controls ' + box.name);
    });
    await page.screenshot({ path:path.join(output, fixture ? 'fixture-german.png' : 'german-compact.png') });
    const dashboardGeometry = await page.evaluate(() => ['[data-screen="suite"] .content','.content > .grid.two','.command-panel','.command-catalog','.content > .grid.two > .grid','.content > .grid.two > .grid > .panel'].map(selector => { const element = document.querySelector(selector); const rect = element.getBoundingClientRect(); const style = getComputedStyle(element); return { selector,x:rect.x,y:rect.y,width:rect.width,height:rect.height,rows:style.gridTemplateRows,columns:style.gridTemplateColumns,position:style.position,overflow:style.overflow }; }));
    check(dashboardGeometry[4].y >= dashboardGeometry[2].y + dashboardGeometry[2].height, 'Long translated cards do not overlap system-scan panel');
    await page.evaluate(() => {
      const test = document.createElement('div');
      test.id = 'localeProbe';
      test.innerHTML = '<span id="probeDynamic">Ready</span><select id="probeOption"><option>Manual</option></select><div class="operation-log">Ready HKLM:\\SYSTEM\\CurrentControlSet</div>';
      document.body.append(test);
    });
    await page.waitForTimeout(150);
    check(await page.locator('#probeOption').inputValue() === 'Manual', 'Implicit option values frozen before translation');
    check(await page.locator('#localeProbe .operation-log').innerText() === 'Ready HKLM:\\SYSTEM\\CurrentControlSet', 'Diagnostic logs remain untouched');
    await page.evaluate(() => document.querySelector('#probeDynamic').textContent = 'Complete');
    await page.waitForTimeout(150);
    const completeLabel = await page.evaluate(() => window.TaC9I18n.t('Complete'));
    check(completeLabel !== 'Complete' && await page.locator('#probeDynamic').innerText() === completeLabel, 'Dynamic messages use the active language catalog');
    await page.selectOption('#suiteLanguage','en');
    check(await page.locator('#probeDynamic').innerText() === 'Complete', 'Switching back restores latest source');
    await page.evaluate(() => localStorage.setItem('tac9.suite.language','unsupported'));
    await page.reload(); await ready();
    check(await page.locator('#suiteLanguage').inputValue() === 'en', 'Unknown stored language safely falls back to English');
    for (const code of ['es','pt','fr','de','ar','en']) {
      await page.selectOption('#suiteLanguage',code);
      if (!fixture && code !== 'en') {
        for (const [message, expected] of [
          ['2 modules detected', catalogs[code]['{0} module{1} detected'].replace('{0}','2').replace('{1}','')],
          ['1 module detected', catalogs[code]['{0} module{1} detected'].replace('{0}','1').replace('{1}','')],
          ['2 fixed volumes · 1 physical device', catalogs[code]['{0} fixed volume{1} · {2} physical device{3}'].replace('{0}','2').replace('{1}','').replace('{2}','1').replace('{3}','')],
          ['10 recognized files (100 MB) will be cleared after backup.', catalogs[code]['{0} recognized files ({1}) will be cleared after backup.'].replace('{0}','10').replace('{1}','100 MB')]
        ]) check(await page.evaluate(message => window.TaC9I18n.t(message), message) === expected, 'Natural dynamic count ' + code + ': ' + message);
      }
      for (const view of ['suite','repair','gpu','installer','debloat','islc','health','socials']) {
        await page.locator('.nav-button[data-view="' + view + '"]').click();
        await page.waitForTimeout(50);
        check(await page.locator('.view.active').getAttribute('data-screen') === view, code + ' navigation to ' + view);
      }
    }
    for (const width of [1024,800]) {
      await page.setViewportSize({width,height:768});
      await page.selectOption('#suiteLanguage','ar');
      await page.waitForTimeout(80);
      const bounds = await page.locator('#suiteLanguage').boundingBox();
      check(bounds.width >= 90 && bounds.x + bounds.width < width, 'Language selector accessible at width ' + width);
    }
    check(errors.length === 0, 'No runtime JS errors: ' + errors.join('; '));
    fs.writeFileSync(path.join(output, fixture ? 'fixture-results.json' : 'ui-results.json'), JSON.stringify({ passed:true,checks,fixture,languages:Object.keys(catalogs),nativeOperationsExecuted:false,layout,dashboardGeometry,errors },null,2));
    console.log(JSON.stringify({ passed:true,checks,fixture,output }));
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
