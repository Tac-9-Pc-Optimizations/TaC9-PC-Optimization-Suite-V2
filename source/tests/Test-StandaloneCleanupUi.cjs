const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const project = path.resolve(__dirname, '..');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(project, '../../design-mockups/tac9-blender-ui-test');
const output = path.join(project, 'test-artifacts/standalone-cleanup-ui');
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
(async () => {
  fs.mkdirSync(output, { recursive:true });
  const browser = await chromium.launch({ headless:true, executablePath:'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe' });
  try {
    const page = await browser.newPage({ viewport:{ width:1600, height:1000 }, reducedMotion:'reduce' });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      // The trim assertions below target classic colors, including in December.
      localStorage.setItem('tac9.suite.appearance.v1','classic');
      window.testMessages=[]; const receivers=[];
      window.chrome=window.chrome||{};
      window.chrome.webview={postMessage:m=>window.testMessages.push(typeof m==='string'?JSON.parse(m):m),addEventListener:(n,f)=>{if(n==='message')receivers.push(f);}};
      window.testDeliver=m=>receivers.forEach(f=>f({data:m}));
    });
    await page.route('**/*', route => {
      const url=new URL(route.request().url());
      if(url.origin!=='http://tac9.test')return route.abort();
      const file=path.resolve(ui,'.'+decodeURIComponent(url.pathname==='/'?'/index.html':url.pathname));
      if(!file.startsWith(ui+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile())return route.fulfill({status:404,body:''});
      let body=fs.readFileSync(file);
      if(file===path.join(ui,'index.html'))body=body.toString().replace('const nativeRuntime = false;','const nativeRuntime = true;').replace('<script type="module" src="./visual-preview.js"></script>','').replace('<link rel="stylesheet" href="./visual-preview.css">','');
      return route.fulfill({contentType:mime[path.extname(file)]||'application/octet-stream',body});
    });
    await page.goto('http://tac9.test/');
    await page.waitForFunction(()=>window.TaC9Workspace&&window.TaC9Native&&window.TaC9Cleanup);
    await page.addStyleTag({content:'#bootSplash {display:none !important;}'});
    await page.evaluate(()=>document.body.classList.remove('booting'));
    const deliver=m=>page.evaluate(m=>window.testDeliver(m),m);
    const runs=()=>page.evaluate(()=>window.testMessages.filter(m=>m.action==='run'));
    await page.locator('.nav-button[data-view="suite"]').click();
    const button=page.locator('.command-catalog [data-workspace="cache-cleanup"]');
    check(await button.count()===1,'One separate command-center cleanup entry');
    check((await button.innerText()).includes('Cleanup'),'Dedicated Cleanup shortcut shown');
    check(await button.locator('.action-icon svg.lucide-brush').count()===1,'Cleanup icon uses an available bundled icon');
    check(!(await page.locator('[data-workspace="personal"]').first().innerText()).includes('Microsoft runtime repair'),'Personal Settings dashboard description is current');
    await button.hover();
    await page.waitForTimeout(250);
    const traces=()=>button.locator(':scope > .tac9-surface-trace rect').evaluateAll(nodes=>nodes.map(n=>({stroke:getComputedStyle(n).stroke,offset:getComputedStyle(n).strokeDashoffset,state:getComputedStyle(n).animationPlayState})));
    const before=await traces();
    check(before.some(p=>p.stroke==='rgb(21, 156, 255)')&&before.some(p=>p.stroke==='rgb(255, 196, 0)'),'Existing blue/yellow trim attached to new row');
    await page.waitForTimeout(350); const after=await traces();
    await page.screenshot({path:path.join(output,'command-center-1600.png')});
    check(before.some((p,i)=>p.offset!==after[i].offset)&&after.every(p=>p.state==='running'),'Trim moves under reduced-motion preference: '+JSON.stringify({before,after,hover:await button.evaluate(n=>n.matches(':hover'))}));
    await page.screenshot({path:path.join(output,'command-center-1600.png')});
    await button.click();
    check(await runs().then(x=>x.length)===0,'Opening cleanup does not start deletion');
    check(await page.locator('.nav-button[data-view="cleanup"]').count()===1,'Cleanup has one dedicated navigation category');
    check(await page.locator('[data-screen="cleanup"]').isVisible(),'Shortcut opens the dedicated Cleanup view');
    check(await page.locator('#cleanupClean').isDisabled(),'No cleanup until scan succeeds');
    check(await page.locator('#cleanupClean').isHidden()&&await page.locator('#cleanupScan.primary-button').isVisible(),'Scan is the primary action before inventory is available');
    check((await page.evaluate(()=>window.testMessages.filter(m=>m.key==='windowsCleanupScan'))).length===0,'Category open does not auto-scan');
    await page.locator('#cleanupScan').click();
    const query=await page.evaluate(()=>window.testMessages.filter(m=>m.action==='query'&&m.key==='windowsCleanupScan'));
    check(query.length===1,'Scan requests the native inventory explicitly');
    const categories=[
      {id:'user-temp',label:'Temporary files',group:'recommended',description:'Temporary files and empty folders. Locked and protected items are skipped.',tempScope:'current-contents',available:true,availabilityState:'limited',limited:true,selectedByDefault:true,fileCount:39,directoryCount:1,bytes:4096,paths:['C:\\Temp']},
      {id:'windows-temp',label:'Windows temporary files',group:'recommended',description:'Windows temporary files and empty folders. Locked and changed items are skipped.',available:true,selectedByDefault:true,fileCount:0,directoryCount:2,bytes:0,paths:[]},
      {id:'delivery-optimization',label:'Delivery Optimization cache',group:'recommended',description:'Windows-managed update cache.',available:true,selectedByDefault:true,fileCount:0,bytes:0,estimateKnown:false,paths:[]},
      {id:'tac9-setup',label:'TaC9 setup and recovery files',group:'recommended',description:'One verified completed update package. The installed Suite, saved rollback copy and recovery files are preserved.',available:true,availabilityState:'ready',selectedByDefault:true,fileCount:1,directoryCount:0,bytes:8192,paths:[]},
      {id:'recycle-bin',label:'Recycle Bin',group:'recommended',description:'Empty your Windows account’s entire Recycle Bin across all drives after confirmation, including items added since scanning.',available:true,selectedByDefault:true,recycleBinScope:'current-user-all-drives',itemCount:3,fileCount:0,directoryCount:0,bytes:1024,paths:[],confirmKind:'recycle'},
      {id:'thumbnails',label:'Thumbnail cache',group:'recommended',description:'Windows rebuilds thumbnails.',available:true,selectedByDefault:true,fileCount:2,bytes:2048,paths:[]},
      {id:'crash-dumps',label:'Crash dumps',group:'recommended',description:'Crash dumps with no age cutoff. Files in use are skipped.',available:true,selectedByDefault:true,fileCount:3,bytes:16384,paths:[]},
      {id:'browser-brave',label:'Brave browser cache',group:'browsers',description:'Can be cleaned while Brave is open. Locked files are skipped individually.',available:true,availabilityState:'ready',selectedByDefault:true,fileCount:3,bytes:400,paths:[]},
      {id:'partial-cache',label:'Partial cache fixture',group:'recommended',description:'Captured files from a limited scan.',available:true,availabilityState:'limited',limited:true,selectedByDefault:true,fileCount:2,bytes:1024,estimateKnown:true,reason:'Only the scanned 2 files can be cleaned. Scan again afterward.',paths:[]},
      {id:'incomplete-cache',label:'Incomplete cache fixture',group:'review',description:'No verified files captured.',available:false,availabilityState:'limited',limited:true,selectedByDefault:true,fileCount:0,bytes:0,estimateKnown:true,paths:[]},
      {id:'nvidia-shaders',label:'NVIDIA shader cache',group:'shaders',description:'Rebuild graphics shaders.',available:true,selectedByDefault:false,fileCount:12,bytes:1048576,paths:[],confirmKind:'shader'},
      {id:'component-cleanup',label:'Windows component cleanup (DISM)',group:'deep',description:'Windows servicing cleanup.',available:true,selectedByDefault:false,fileCount:0,bytes:0,estimateKnown:false,paths:[],confirmKind:'deep'}
    ];
    // The input fixture intentionally places Recycle Bin before other Recommended rows.
    const presetIds=['user-temp','windows-temp','delivery-optimization','tac9-setup','thumbnails','crash-dumps','browser-brave','partial-cache','recycle-bin'];
    const checkedIds=()=>page.locator('[data-cleanup-id]:checked').evaluateAll(nodes=>nodes.map(node=>node.dataset.cleanupId));
    await deliver({type:'query',key:'windowsCleanupScan',success:true,data:{scanId:'ui-fixture-scan',categories}});
    await page.screenshot({path:path.join(output,'cleanup-scanned-1600.png')});
    check(await page.locator('#cleanupClean.primary-button').isVisible()&&await page.locator('#cleanupScan.secondary-button').isVisible(),'Clean selected becomes the primary action and rescanning stays available');
    check(await page.locator('details.cleanup-optional[open]').count()===0,'Optional groups are initially collapsed');
    check(await page.locator('.cleanup-paths[open]').count()===0,'Technical details are initially collapsed');
    for (const width of [390,768,900,1024,1280,1600]) {
      for (const height of [600,720,844,900,1080]) {
        await page.setViewportSize({width,height});
        const fits = await page.locator('#cleanupContent').evaluate(node => {
          const button = node.querySelector('#cleanupClean').getBoundingClientRect();
          return node.scrollWidth <= node.clientWidth + 2 && button.width > 0 && button.height > 0 && button.width <= node.clientWidth + 2;
        });
        check(fits, 'Scanned cleanup and its primary action fit '+width+'×'+height);
      }
    }
    await page.setViewportSize({width:1600,height:1000});
    for (const id of ['windows-temp','user-temp','recycle-bin','tac9-setup','partial-cache']) {
      await page.locator('[data-cleanup-disclosure="category-'+id+'"] > summary').click();
    }
    await page.locator('.cleanup-protected > summary').click();
    assert.deepEqual(await checkedIds(),presetIds);checks++;
    check(await page.locator('[data-cleanup-id]').count()===12,'Preset fixture contains requested categories, manual controls and both partial-scan states');
    check(await page.locator('[data-cleanup-id="tac9-setup"]').isEnabled()&&await page.locator('[data-cleanup-id="tac9-setup"]').isChecked(),'Verified completed update package is available and checked');
    const folderOnly=page.locator('[data-cleanup-id="windows-temp"]');
    check(await folderOnly.isEnabled()&&await folderOnly.isChecked(),'Folder-only temporary cleanup is available despite zero files and zero bytes');
    check((await folderOnly.locator('xpath=ancestor::article').innerText()).includes('0 files · 2 folders')&&(await folderOnly.locator('xpath=ancestor::article').innerText()).includes('0 B'),'Folder-only category shows exact directory count without invented byte savings');
    check((await page.locator('[data-cleanup-id="user-temp"]').locator('xpath=ancestor::article').innerText()).includes('39 files · 1 folder'),'Mixed temporary category shows both files and folders');
    check(!await page.locator('[data-cleanup-id="nvidia-shaders"]').isChecked()&&!await page.locator('[data-cleanup-id="component-cleanup"]').isChecked(),'Shaders and DISM remain unchecked');
    check((await page.locator('[data-cleanup-id="recycle-bin"]').evaluate(n=>n.closest('.cleanup-group').getAttribute('aria-label')))==='Recommended Cleanup','Recycle Bin belongs to Recommended Cleanup');
    check((await page.locator('[data-cleanup-id="recycle-bin"]').evaluate(n=>[...n.closest('.cleanup-group').querySelectorAll('[data-cleanup-id]')].at(-1).dataset.cleanupId))==='recycle-bin','Recycle Bin is last in Recommended even when input order differs');
    const recycleText=await page.locator('[data-cleanup-id="recycle-bin"]').locator('xpath=ancestor::article').innerText();
    check(recycleText.includes('3 recycled items')&&!/0 files|3 files/.test(recycleText),'Native Recycle Bin shows shell item counts, not fabricated file counts');
    check(await page.locator('[data-cleanup-id="browser-brave"]').isEnabled()&&await page.locator('[data-cleanup-id="browser-brave"]').isChecked(),'Running browser cache remains available and selected');
    check((await page.locator('[data-cleanup-id="browser-brave"]').locator('xpath=ancestor::article').locator('[data-cleanup-availability]').textContent())==='Ready','Available browser has a clear Ready status');
    check((await page.locator('[data-cleanup-id="tac9-setup"]').locator('xpath=ancestor::article').locator('[data-cleanup-availability]').textContent())==='Ready','Verified completed setup leftovers show Ready');
    check((await page.locator('[data-cleanup-id="tac9-setup"]').locator('xpath=ancestor::article').innerText()).includes('saved rollback copy and recovery files are preserved'),'Verified setup cleanup retains its recovery protection disclosure');
    check(await page.locator('.cleanup-category.unavailable').count()===0,'Categories are not given blanket dimmed unavailable styling');
    const partial=page.locator('[data-cleanup-id="partial-cache"]');
    const incomplete=page.locator('[data-cleanup-id="incomplete-cache"]');
    check(await partial.isEnabled()&&await partial.isChecked(),'Captured partial batches are selectable and included in their recommended default');
    check((await partial.locator('xpath=ancestor::article').locator('[data-cleanup-availability]').textContent())==='Partial scan','A limited scan with verified files is labelled Partial scan');
    check(await incomplete.isDisabled()&&!await incomplete.isChecked(),'Limited scans with no verified files cannot be selected');
    check((await incomplete.locator('xpath=ancestor::article').locator('[data-cleanup-availability]').textContent())==='Scan incomplete','A limited scan without files is labelled Scan incomplete');
    check((await partial.locator('xpath=ancestor::article').innerText()).includes('1.0 KB')&&(await partial.locator('xpath=ancestor::article').innerText()).includes('2 files'),'Partial scan reports the exact captured size and file count');
    check((await partial.locator('xpath=ancestor::article').innerText()).includes('scan again after cleanup to review more'),'Partial scan explains that remaining files require a new scan');
    check((await page.locator('#cleanupCategories').innerText()).includes('Windows manages size'),'Unknown Windows API size is disclosed');
    check((await page.locator('.cleanup-protected').innerText()).includes('does not apply to items already in the Recycle Bin'),'Protection copy explicitly excludes items already in the Recycle Bin');
    await page.locator('#cleanupClearSelection').click();
    check((await checkedIds()).length===0&&await page.locator('#cleanupClean').isDisabled(),'Clear selection removes every checkmark and disables cleanup');
    await page.locator('#cleanupSelectRecommended').click();
    assert.deepEqual(await checkedIds(),presetIds);checks++;
    await page.locator('#cleanupClean').click();
    check(await page.locator('#cleanupConfirm').isVisible(),'Default preset still opens confirmation');
    check((await page.locator('#cleanupConfirmNotes').innerText()).includes('eligible files added or changed since the scan'),'Temp confirmation covers changes since the preview');
    check((await page.locator('#cleanupConfirmNotes').innerText()).includes('Permanently empty your Windows account’s entire Recycle Bin across all drives, including items added since scanning.'),'Default Recycle Bin selection discloses the whole account and items added after scanning');
    check(!(await page.locator('#cleanupConfirmNotes').innerText()).includes('Shader reset'),'Preset does not request unselected shader reset');
    check(await runs().then(x=>x.length)===0,'Default selections never issue cleanup before confirmation');
    await page.locator('#cleanupConfirmCancel').click();
    await page.locator('details[data-cleanup-disclosure="group-1"] > summary').click();
    await page.locator('[data-cleanup-id="nvidia-shaders"]').check();
    await page.locator('#cleanupClean').click();
    check(await page.locator('#cleanupConfirm').isVisible(),'Cleanup confirmation shown');
    check((await page.locator('#cleanupConfirmNotes').innerText()).includes('temporarily stutter'),'Shader rebuild effect is disclosed');
    check((await page.locator('#cleanupConfirmNotes').innerText()).includes('Permanently empty your Windows account’s entire Recycle Bin across all drives, including items added since scanning.'),'Whole-account Recycle Bin deletion is disclosed with other selections');
    check((await page.locator('#cleanupConfirmItems').innerText()).endsWith('Recycle Bin'),'Confirmation lists Recycle Bin after selected shader cleanup');
    check(await runs().then(x=>x.length)===0,'No cleanup before confirmation');
    await page.locator('#cleanupConfirmCancel').click();
    check(await runs().then(x=>x.length)===0,'Cancel sends no operation');
    await page.locator('#cleanupClean').click();
    await page.locator('#cleanupConfirmAccept').click();
    const sent=(await runs()).at(-1);
    assert.deepEqual(sent.payload,{scanId:'ui-fixture-scan',selectedIds:[...presetIds.filter(id=>id!=='recycle-bin'),'nvidia-shaders','recycle-bin'],confirmCleanup:true,confirmRecycleBin:true,confirmShaderReset:true,confirmDeepCleanup:false});checks++;
    check(sent.key==='windowsCleanupSelected','Cleanup uses the selected native operation');
    check(await page.locator('#operationStages .operation-stage').count()>=1,'Cleanup has live activity progress');
    const data={Success:false,Results:[{Id:'user-temp',Details:['File in use: active.tmp'],Label:'Temporary files',Status:'Partial',Message:'Locked file retained.',DeletedFiles:39,DeletedDirectories:1,DeletedBytes:4096,SkippedFiles:1,FailedFiles:0},{Label:'Windows temporary files',Status:'OK',Message:'Verified empty temporary folders removed.',DeletedFiles:0,DeletedDirectories:2,DeletedBytes:0,SkippedFiles:0,FailedFiles:0},{Label:'Brave browser cache',Status:'Partial',Message:'Browser stayed open. Locked files skipped; eligible cache files removed.',DeletedFiles:2,DeletedDirectories:0,DeletedBytes:400,SkippedFiles:1,FailedFiles:0},{Id:'recycle-bin',Label:'Recycle Bin',Status:'OK',Message:'Your Windows account’s Recycle Bin is empty across all drives.',BytesMeasured:false,DeletedFiles:0,DeletedDirectories:0,DeletedBytes:0,SkippedFiles:0,FailedFiles:0}]};
    await deliver({type:'operation',key:'windowsCleanupSelected',done:true,success:false,value:100,message:'Fixture failure.'});
    await deliver({type:'operationResult',key:'windowsCleanupSelected',success:false,message:'Fixture failure.',data});
    await page.locator('#operationClose').click();
    check((await page.locator('#cleanupCategories').innerText()).includes('Locked file retained.'),'Partial outcome remains available after failure');
    check((await page.locator('#cleanupCategories').innerText()).includes('41 counted files'),'Report shows actual counted removals');
    check((await page.locator('#cleanupCategories').innerText()).includes('41 counted files · 3 folders'),'Report sums actual deleted directories independently of file counts');
    check((await page.locator('#cleanupCategories').innerText()).includes('0 B · 0 files · 2 folders'),'Folder-only result reports no measured file bytes');
    check((await page.locator('#cleanupCategories').innerText()).includes('Measured bytes count file data only; empty folders do not add bytes'),'Report explains the byte measurement excludes empty folders');
    check((await page.locator('#cleanupCategories').innerText()).includes('Browser stayed open. Locked files skipped'),'Open-browser cleanup reports individual locked files without blocking its whole category');
    check((await page.locator('.cleanup-result').filter({hasText:'Recycle Bin'}).innerText()).includes('Windows-managed cleanup'),'Native Recycle Bin result reports its Windows-managed outcome without measured deletion counts');
    check((await page.locator('.cleanup-result').filter({hasText:'Recycle Bin'}).innerText()).includes('Recycle Bin is empty across all drives'),'Native Recycle Bin completion remains visible beside measured file cleanup');
    check(await page.locator('#cleanupClean').isDisabled(),'Previous scan is invalidated after any result');
    await page.getByText('Why items were kept', {exact:true}).click();
    check(await page.getByText('File in use: active.tmp', {exact:true}).isVisible(),'Temp report exposes the retained item and reason');
    for(const viewport of [{width:1600,height:1000},{width:1280,height:720},{width:390,height:844}]) {
      await page.setViewportSize(viewport);
      await page.locator('.nav-button[data-view="cleanup"]').click();
      await page.screenshot({path:path.join(output,'cleanup-'+viewport.width+'.png')});
      check(!await page.locator('#cleanupContent').evaluate(n=>n.scrollWidth>n.clientWidth+2),'Cleanup content fits '+viewport.width);
      check(await page.locator('.nav-button[data-view="cleanup"]').evaluate(n=>{const r=n.getBoundingClientRect(),s=n.closest('.sidebar').getBoundingClientRect();return r.top>=s.top-2&&r.bottom<=s.bottom+2;}),'Active Cleanup navigation remains within scrolling sidebar '+viewport.width);
      check(await page.locator('.cleanup-side').evaluate(n=>{const r=n.getBoundingClientRect(),c=n.closest('#cleanupContent').getBoundingClientRect();return r.bottom<=c.bottom+2||getComputedStyle(c).overflowY==='auto';}),'Cleanup selection remains accessible at '+viewport.width);
    }
    await page.setViewportSize({width:1600,height:1000});
    await page.locator('#cleanupScan').click();
    await deliver({type:'query',key:'windowsCleanupScan',success:true,data:{scanId:'prior-to-personal',categories}});
    const beforePersonalRuns = (await runs()).length;
    await deliver({type:'operationResult',key:'windowsApplyPersonal',success:false,data:{recommendedCleanup:null}});
    check(await page.locator('#cleanupClean').isEnabled(),'A skipped Personal Settings cleanup must not claim a new result.');
    const outcome = {success:true,exitCode:0,message:'Recommended Cleanup finished.',data:{
      Success:true, Warning:true, Message:'Recommended Cleanup removed two files.',
      Results:[{Id:'chrome-cache',Label:'Chrome cache',Status:'OK',DeletedFiles:2,DeletedBytes:512,SkippedFiles:1}],
      DeferredCategories:[{Label:'Firefox cache',SkippedFiles:3}]
    }};
    await deliver({type:'operationResult',key:'windowsApplyPersonal',success:false,data:{recommendedCleanup:outcome}});
    check(await page.locator('#cleanupClean').isDisabled() && await page.locator('[data-cleanup-id]').count()===0,'A Personal Settings cleanup invalidates the previous standalone scan.');
    check((await page.locator('.cleanup-report-summary').innerText()).includes('4 skipped') && (await page.locator('.cleanup-report').innerText()).includes('Chrome cache'),'Last cleanup reports the nested result and deferred files even after partial Debloat.');
    check(await page.locator('.cleanup-notice.error').count()===0, 'A parent failure cannot downgrade a successful cleanup receipt.');
    check((await runs()).length===beforePersonalRuns,'Displaying a Personal Settings cleanup result must never start another cleanup.');
    await page.locator('#cleanupScan').click();
    await deliver({type:'query',key:'windowsCleanupScan',success:true,data:{scanId:'ui-setup-empty',categories:[{id:'tac9-setup',label:'TaC9 setup and recovery files',group:'recommended',description:'Remove verified leftovers from a completed Suite update. The installed Suite, saved rollback copy and recovery files are preserved.',available:false,availabilityState:'empty',selectedByDefault:true,reason:'No verified completed-update leftovers. Installed Suite, rollback and recovery files are preserved.',fileCount:0,directoryCount:0,bytes:0,paths:[]}]}});
    check(await page.locator('[data-cleanup-id="tac9-setup"]').isDisabled()&&!await page.locator('[data-cleanup-id="tac9-setup"]').isChecked(),'Setup with no verified leftovers becomes unavailable and unchecked');
    check((await page.locator('[data-cleanup-availability]').textContent())==='Nothing to clean','Empty setup inventory is normal Nothing to clean, not a permanent Protected state');
    await page.locator('#cleanupSelectRecommended').click();
    check((await checkedIds()).length===0&&await page.locator('#cleanupClean').isDisabled(),'Recommended cannot reselect a now-empty setup category');
    await page.screenshot({path:path.join(output,'cleanup-setup-empty-1600.png')});
    await page.locator('.nav-button[data-view="suite"]').click();
    await page.locator('[data-workspace="cards"]').first().click();
    await deliver({type:'query',key:'windowsCatalog',success:true,data:[{order:6,name:'Full System Cleanup',category:'Cleanup',description:'Old card',selected:true,state:'Action',reversible:false},{order:7,name:'Power Plan V2',category:'Power',description:'Fixture',selected:false,state:'Applied',reversible:true}]});
    check(!(await page.locator('#workspaceBody').innerText()).includes('Full System Cleanup'),'Old cleanup card removed even from stale catalog responses');
    check((await page.locator('#workspaceBody').innerText()).includes('Power Plan V2'),'Other Windows card remains available');
    check(errors.length===0,'No browser errors: '+errors.join('; '));
    fs.writeFileSync(path.join(output,'results.json'),JSON.stringify({checks,errors,nativeActionsWereMocked:true},null,2));
    console.log('PASS: '+checks+' standalone cleanup UI checks. Native deletion never invoked. '+output);
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
