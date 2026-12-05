const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
const output = path.resolve(__dirname, '../test-artifacts/advanced-live-ui');
const mime = { '.html':'text/html','.js':'text/javascript','.css':'text/css','.png':'image/png','.jpg':'image/jpeg','.svg':'image/svg+xml','.webp':'image/webp','.woff2':'font/woff2','.ttf':'font/ttf','.json':'application/json','.glb':'model/gltf-binary' };
let checks=0;
function check(value,message) { assert(value,message); checks++; }

(async () => {
  fs.mkdirSync(output,{recursive:true});
  const browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe'});
  try {
    const page=await browser.newPage({viewport:{width:1600,height:1000}});
    const errors=[];
    page.on('pageerror',error => errors.push(error.message));
    await page.addInitScript(() => {
      window.testMessages=[];
      const receivers=[];
      window.chrome=window.chrome || {};
      window.chrome.webview={postMessage:m => window.testMessages.push(typeof m==='string'?JSON.parse(m):m),addEventListener:(name,handler) => {if(name==='message') receivers.push(handler);}};
      window.testDeliver=message => receivers.forEach(handler => handler({data:message}));
    });
    await page.route('**/*',route => {
      const url=new URL(route.request().url());
      if(url.origin!=='http://tac9.test') return route.abort();
      const file=path.resolve(ui,'.'+decodeURIComponent(url.pathname==='/'?'/index.html':url.pathname));
      if(!file.startsWith(ui+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile()) return route.fulfill({status:404,body:''});
      let body=fs.readFileSync(file);
      if(file===path.join(ui,'index.html')) body=body.toString().replace('const nativeRuntime = false;','const nativeRuntime = true;').replace('<script type="module" src="./visual-preview.js"></script>','').replace('<link rel="stylesheet" href="./visual-preview.css">','');
      return route.fulfill({contentType:mime[path.extname(file)]||'application/octet-stream',body});
    });
    await page.goto('http://tac9.test/');
    await page.waitForFunction(() => window.TaC9Workspace && window.TaC9Native);
    await page.addStyleTag({content:'#bootSplash {display:none !important;}'});
    await page.evaluate(() => document.body.classList.remove('booting'));

    const fixture=[
      {id:'THREADED_DPC',name:'Threaded DPC',description:'Fixture only',recommended:'Enabled',reboot:true,options:[{label:'Default / Delete setting',value:'DEFAULT'},{label:'Enabled',value:'1'},{label:'Disabled',value:'0'}],savedLabel:'Disabled',savedValue:'0',liveLabel:'Enabled',liveValue:'1'},
      {id:'IO_PAGE_LOCK_LIMIT',name:'IOPageLockLimit',description:'Fixture only',recommended:'Default / Delete value',reboot:true,options:[{label:'Default / Delete value',value:'DEFAULT'},{label:'50 MB',value:'52428800'}],savedLabel:'50 MB',savedValue:'52428800',liveLabel:'Default / Delete value',liveValue:'DEFAULT'}
    ];
    const deliver=data => page.evaluate(data => window.testDeliver({type:'query',key:'windowsRegistry',success:true,data}),data);
    const threaded=page.locator('[data-registry-value="THREADED_DPC"]');
    const pageLock=page.locator('[data-registry-value="IO_PAGE_LOCK_LIMIT"]');

    await page.evaluate(data => {window.TaC9Workspace.state.data.windowsRegistry=data; window.TaC9Workspace.open('registry');},fixture);
    check(await page.locator('[data-registry-value]').count()===0,'Opening Advanced Registry waits for fresh values instead of rendering cached rows.');
    check((await page.locator('#workspaceBody').innerText()).includes('Reading the current system state'),'Fresh registry query displays loading state.');
    await deliver(fixture);
    check(await threaded.inputValue()==='1','Fresh live DWORD wins over a disagreeing saved value.');
    check(await pageLock.inputValue()==='DEFAULT','Verified absence wins over a stale saved explicit value.');
    check((await threaded.locator('xpath=ancestor::article').locator('.control-state').innerText()).includes('Enabled'),'Live status and dropdown agree.');

    await threaded.selectOption('0');
    await page.locator('#workspaceSearch').fill('Threaded');
    check(await threaded.inputValue()==='0','An intentional pending selection survives filtering and redraw.');
    check((await threaded.locator('xpath=ancestor::article').locator('.control-state').innerText()).includes('Enabled'),'Pending selection does not change the displayed live state.');
    await page.locator('[data-registry-apply="THREADED_DPC"]').click();
    check((await page.locator('#confirmMessage').innerText()).includes('Disabled'),'Apply confirmation uses the intentional pending selection.');
    await page.locator('#confirmCancel').click();
    await page.locator('#workspaceSearch').fill('');

    await page.locator('#registryRefresh').click();
    await deliver(fixture.map(item => ({...item})));
    check(await threaded.inputValue()==='1','An explicit fresh query restores the current live selection.');
    check(await pageLock.inputValue()==='DEFAULT','Refresh preserves the DEFAULT removal sentinel.');
    await page.evaluate(() => {window.TaC9Workspace.close(); window.TaC9Workspace.open('registry');});
    check(await page.locator('[data-registry-value]').count()===0,'Reopening does not flash old selected or live values.');
    await deliver(fixture.map(item => item.id==='THREADED_DPC'?{...item,liveValue:'0',liveLabel:'Disabled',savedValue:'1'}:{...item}));
    check(await threaded.inputValue()==='0','Reopened registry uses the newly read value.');
    const queries=() => page.evaluate(() => window.testMessages.filter(message => message.action==='query' && message.key==='windowsRegistry').length);
    const beforeFailure=await queries();
    await page.evaluate(() => window.TaC9Workspace.handleOperationResult({key:'windowsApplyRegistry',success:false,message:'Fixture read-back failure after a partial write.'}));
    check(await queries()===beforeFailure+1,'A failed advanced apply refreshes live values to expose any partial write.');
    await deliver(fixture);
    check(await threaded.inputValue()==='1','Failure refresh displays the actual resulting live value.');
    await page.evaluate(() => window.TaC9Workspace.handleOperationResult({key:'windowsApplyServices',success:false,message:'Unrelated fixture failure.'}));
    check(await queries()===beforeFailure+1,'Unrelated operation failures do not refresh Advanced Registry.');
    check((await page.evaluate(() => window.testMessages.filter(message => message.action==='run'))).length===0,'All native mutations remain unrequested.');
    check(errors.length===0,'No browser script errors: '+errors.join('; '));
    await page.screenshot({path:path.join(output,'advanced-live-values.png')});
    fs.writeFileSync(path.join(output,'results.json'),JSON.stringify({checks,errors,nativeActionsWereMocked:true},null,2));
    console.log(`PASS: ${checks} advanced live UI checks. Native actions were mocked. Screenshots: ${output}`);
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode=1; });
