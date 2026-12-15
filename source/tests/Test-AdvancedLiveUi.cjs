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
    const category=page.getByRole('combobox',{name:'Filter by category'});
    check(await page.locator('.optimization-section').count()===2,'Advanced settings are grouped by purpose.');
    await category.selectOption('Storage & memory');
    check(await threaded.count()===0 && await pageLock.isVisible(),'The registry category isolates storage and memory.');
    check(await page.locator('.optimization-reboot').isVisible(),'Restart warnings remain visible in the filtered list.');
    await category.selectOption('');
    check(await threaded.inputValue()==='0','A pending registry value survives category changes.');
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
    if (await page.locator('#resultToastClose').isVisible()) await page.locator('#resultToastClose').click();
    await page.screenshot({path:path.join(output,'advanced-live-values.png')});
    await exerciseLists(page);
    check((await page.evaluate(() => window.testMessages.filter(message => message.action==='run'))).length===0,'All native mutations remain unrequested.');
    check(errors.length===0,'No browser script errors: '+errors.join('; '));
    fs.writeFileSync(path.join(output,'results.json'),JSON.stringify({checks,errors,nativeActionsWereMocked:true},null,2));
    console.log(`PASS: ${checks} advanced live UI checks. Native actions were mocked. Screenshots: ${output}`);
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode=1; });

async function exerciseLists(page) {
  const category=page.getByRole('combobox',{name:'Filter by category'});
  const search=page.locator('#workspaceToolbar input[type="search"]');
  const show=(kind,key,data)=>page.evaluate(({kind,key,data})=>{
    window.TaC9Workspace.close();
    window.TaC9Workspace.open(kind);
    if (key==='windowsPersonalTweaks') data.requestId=window.TaC9Workspace.state.personalTweaks.request;
    window.testDeliver({type:'query',key,success:true,data});
  },{kind,key,data});
  async function fits() {
    return page.locator('#workspaceBody,#workspaceToolbar,.optimization-list > article').evaluateAll(nodes=>
      nodes.every(node=>node.scrollWidth<=node.clientWidth+1));
  }
  const cards=[
    {order:1,name:'Gaming Optimizations',selected:true,state:'Mixed'},
    {order:17,name:'DISM + SFC Full Repair',category:'Windows Image Repair',soloOnly:true,state:'Action'},
    {order:27,name:'FULL Disable IPv6 - Caution',description:'Can break VPN and Xbox connectivity.',reversible:true,state:'Mixed'}
  ];
  await show('cards','windowsCatalog',cards);
  check(await page.locator('.optimization-section').count()===3,'Cards are grouped by purpose.');
  check(await page.locator('[data-card-run="17"]').isVisible(),'A separate repair is still available.');
  await category.selectOption('Network settings');
  check(await page.locator('.control-copy strong').innerText()==='FULL Disable IPv6 - Caution','Card title retains caution with no prefixed number.');
  check(await page.getByText('Can break VPN and Xbox connectivity.').isVisible(),'Card warning remains visible.');
  check(await page.locator('[data-optimization-source="card:27"]').isVisible(),'Filtered cards retain source links.');
  await page.locator('[data-card-select="27"]').check();
  check((await page.locator('#workspaceApplyCards').innerText()).includes('2'),'The apply count includes checked controls in other groups.');
  await search.fill('IPv6');
  await page.locator('[data-card-view="27"]').click();
  await page.locator('#workspaceBack').click();
  check(await search.inputValue()==='IPv6' && await category.inputValue()==='Network settings','Returning from details restores both filters.');
  await search.fill('empty fixture');
  check(await page.getByText(/No matches/).isVisible(),'An empty result gives recovery guidance.');
  await search.fill('');
  await category.selectOption('');
  check(await page.locator('[data-card-select="27"]').isChecked(),'Card selection persists across filters.');
  await page.screenshot({path:path.join(output,'grouped-cards.png')});
  await show('repair-tools','windowsCatalog',cards);
  check(await page.locator('[data-card-run="17"]').isVisible() && !await page.locator('#workspaceApplyCards').count(),'A run-only group has no bulk action.');
  const services=[
    {name:'WSearch',displayName:'Windows Search',targetStartMode:'Auto',targetState:'Running',liveState:'Running',current:'Auto',selected:true},
    {name:'CaptureService_00000',actualName:'CaptureService_2def',displayName:'Capture Service',targetStartMode:'Manual',targetState:'Stopped',liveState:'Stopped',current:'Manual'},
    {name:'Futuremark SystemInfo Service',displayName:'SystemInfo'},
    {name:'Steam Client Service',displayName:'Steam Client'}
  ];
  await show('services','windowsServices',services);
  check(await category.inputValue()==='' && await search.inputValue()==='','Opening a different list clears both filters.');
  await category.selectOption('Gaming & Xbox');
  check(await page.locator('[data-service-mode]').count()===2,'Multiword service names and per-user instances group correctly.');
  await search.fill('2def');
  const mode=page.locator('[data-service-mode="CaptureService_00000"]');
  check(await mode.isVisible() && await page.locator('[data-service-mode]').count()===1,'Actual service names are searchable.');
  await mode.selectOption('Manual');
  await page.locator('[data-service-select="CaptureService_00000"]').check();
  await search.fill('');
  await category.selectOption('');
  check(await mode.inputValue()==='Manual' && await page.locator('[data-service-select="CaptureService_00000"]').isChecked(),'Service mode and selection survive redrawing.');
  check(await page.locator('[data-optimization-source="service:CaptureService_00000"]').isVisible(),'Service source retains its technical ID.');
  await page.setViewportSize({width:1024,height:600});
  check(await fits() && await page.locator('.control-state').first().isVisible(),'Narrow views retain current values and fit the available width.');
  check(await page.locator('#workspaceBody').evaluate(el=>el.clientHeight>=220),'Service rows retain usable space at 1024 by 600.');
  await page.screenshot({path:path.join(output,'grouped-services-narrow.png')});
  const items=['game-mode','disablelocation','gamedvr_fsebehavior'].map((id,index)=>({
    id,label:['Game Mode','Location','Fullscreen behavior'][index],available:true,canReset:true,state:'Applied',
    registryValues:'Test value',applySource:'Apply fixture',resetSource:'Reset fixture'
  }));
  await show('personal-tweaks','windowsPersonalTweaks',{items});
  const risk=page.locator('#personalTweaksRisk');
  await risk.waitFor({state:'visible'});
  check(!await risk.locator('#tweaksRiskCheck').isChecked() && await risk.locator('#tweaksRiskContinue').isDisabled(),'Individual tweaks require consent at narrow widths too.');
  await risk.locator('#tweaksRiskCheck').check();
  await risk.locator('#tweaksRiskContinue').click();
  await risk.waitFor({state:'detached'});
  check(await page.locator('.optimization-section').count()===3,'Individual tweaks are grouped by purpose.');
  check(await page.locator('.personal-tweak-item .tweak-effect').evaluateAll(rows=>rows.length===3 && rows.every(row=>row.innerText.trim() && row.scrollWidth<=row.clientWidth+1)),'Tweak effects are readable at narrow widths.');
  await category.selectOption('Performance & startup');
  await search.fill('game');
  check(await page.locator('[data-personal-source="game-mode"]').isVisible(),'Tweak source link remains available with two filters.');
  await page.locator('[data-personal-tweak-id="game-mode"]').click();
  await page.locator('#workspaceBack').click();
  check(await risk.count()===0,'Returning from details within the same visit keeps consent.');
  check(await search.inputValue()==='game' && await category.inputValue()==='Performance & startup','Returning from a tweak restores both filters.');
  check(await fits(),'Narrow tweak controls fit the available width.');
  await page.screenshot({path:path.join(output,'grouped-tweaks-narrow.png')});
}
