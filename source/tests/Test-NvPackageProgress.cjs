const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const operationKey = process.argv.includes('--choose-driver') ? 'gpuChoose' : 'gpu';
const ui = path.resolve(__dirname, '../../../design-mockups/tac9-blender-ui-test');
const output = path.resolve(__dirname, '../test-artifacts/nv-package-progress');
const types = { '.js':'text/javascript', '.html':'text/html', '.css':'text/css', '.png':'image/png', '.webp':'image/webp', '.svg':'image/svg+xml', '.woff2':'font/woff2', '.ttf':'font/ttf', '.glb':'model/gltf-binary' };
(async () => {
  fs.mkdirSync(output,{recursive:true});
  const browser = await chromium.launch({headless:true, executablePath:'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe'});
  try {
    const page = await browser.newPage({viewport:{width:1920,height:1080}});
    const errors=[];
    page.on('pageerror',error=>errors.push(error.message));
    await page.addInitScript(() => {
      window.testNativeMessages=[];
      window.chrome=window.chrome||{};
      window.chrome.webview={postMessage:message=>window.testNativeMessages.push(message),addEventListener:()=>{}};
    });
    await page.route('**/*',route=>{
      const url=new URL(route.request().url());
      if(url.origin!=='http://tac9.test') return route.abort();
      const file=path.resolve(ui,'.'+decodeURIComponent(url.pathname==='/'?'/index.html':url.pathname));
      if(!file.startsWith(ui+path.sep)||!fs.existsSync(file)) return route.fulfill({status:404,body:''});
      let body=fs.readFileSync(file);
      if(file===path.join(ui,'index.html')) body=body.toString().replace('const nativeRuntime = false;','const nativeRuntime = true;')
        .replace('<script type="module" src="./visual-preview.js"></script>','').replace('<link rel="stylesheet" href="./visual-preview.css">','');
      return route.fulfill({contentType:types[path.extname(file)]||'application/octet-stream',body});
    });
    await page.goto('http://tac9.test/');
    await page.waitForFunction(()=>typeof window.runPreviewOperation==='function'&&window.TaC9Native);
    assert.notEqual(await page.locator('[data-confirm-operation="gpuChoose"] strong').getAttribute('data-tac9-title-text'),null,'Selected-driver title was not attached in native mode');
    assert.notEqual(await page.locator('[data-confirm-operation="gpuChoose"]').getAttribute('data-tac9-surface-trace'),null,'Selected-driver hover trim was not attached in native mode');
    await page.addStyleTag({content:'#bootSplash { display:none !important; }'});
    await page.evaluate(key=>{document.body.classList.remove('booting');return runPreviewOperation(key);}, operationKey);
    const post=message=>page.evaluate(message=>window.TaC9Native.receive({type:'operation',done:false,success:true,...message}),message);
    for(let i=0;i<120;i++) await post({value:22+Math.min(9,Math.floor(i/12)),stageIndex:1,title:'Downloading / extracting NVIDIA package',message:`NVCleanstall PACKAGE: Downloading / extracting NVIDIA package | Tool step: ${Math.min(100,i)}.0% | Process I/O read 2.59 MiB/s, write 2.44 MiB/s | Activity observed | Elapsed 02:${String(i%60).padStart(2,'0')}`});
    assert.equal(await page.locator('#operationLog [data-nv-phase="PACKAGE"]').count(),1,'Heartbeat spam created multiple rows');
    assert((await page.locator('#operationStages .active').innerText()).toLowerCase().includes('whql'));
    assert.equal(await page.locator('#operationStages .done').count(),1,'Package marked verified before finishing');
    assert.equal(await page.locator('#operationOverlay').evaluate(el=>el.classList.contains('operation-traces-running')),true);
    assert.equal(await page.locator('#operationPercent').innerText(),'31%');
    assert((await page.locator('#operationDescription').innerText()).includes('still queued'));
    const trace=page.locator('#operationStages .active .trace-blue-core');
    const offset=await trace.evaluate(el=>getComputedStyle(el).strokeDashoffset);
    await page.waitForTimeout(250);
    assert.notEqual(await trace.evaluate(el=>getComputedStyle(el).strokeDashoffset),offset,'Active trim is not moving');
    for(const width of [1920,1280,760]) {
      await page.setViewportSize({width,height:width===1920?1080:width===1280?720:620});
      await page.waitForTimeout(200);
      const geometry=await page.locator('#operationLog [data-nv-phase="PACKAGE"] .operation-log-message').evaluate(el=>{
        const r=el.getBoundingClientRect();return{width:el.clientWidth,scroll:el.scrollWidth,left:r.left,right:r.right,viewport:innerWidth};
      });
      assert(geometry.scroll<=geometry.width+1&&geometry.left>=0&&geometry.right<=geometry.viewport,`Activity text clipped at ${width}`);
      await page.screenshot({path:path.join(output,`gpu-download-${width}.png`)});
    }
    await post({value:31,stageIndex:1,message:'NVCleanstall PACKAGE: Downloading / extracting NVIDIA package | Tool percentage unavailable | Process I/O read 0.00 MiB/s, write 0.00 MiB/s | No new activity observed for 75s; waiting on NVCleanstall. Check the connection if this continues | Elapsed 04:20'});
    assert.equal(await page.locator('#operationLog [data-nv-phase="PACKAGE"]').count(),1);
    assert((await page.locator('#operationLog [data-nv-phase="PACKAGE"]').innerText()).includes('Tool percentage unavailable'));
    assert.equal(await page.locator('#operationOverlay').evaluate(el=>el.classList.contains('operation-traces-running')),true);
    await page.screenshot({path:path.join(output,'gpu-quiet-760.png')});
    await post({value:38,stageIndex:1,title:'Finalizing clean NVIDIA package',message:'NVCleanstall FINALIZE: Finalizing clean NVIDIA package | Tool step: 100.0% | Elapsed 00:09'});
    assert.equal(await page.locator('#operationLog [data-nv-phase="FINALIZE"]').count(),1);
    assert.equal(await page.locator('#operationStages .done').count(),1);
    await post({value:38,stageIndex:1,done:true,success:false,message:'NVCleanstall closed before the clean driver package was ready.'});
    assert.equal(await page.locator('#operationPercent').innerText(),'38%','Failure became 100%');
    assert.equal(await page.locator('#operationOverlay').evaluate(el=>el.classList.contains('operation-traces-running')),false);
    assert((await page.locator('#operationLog [data-nv-phase="FINALIZE"] strong').innerText()).includes('ERROR'));
    assert((await page.locator('#operationStages').innerText()).includes('Not run'));
    await page.evaluate(()=>runPreviewOperation('dism'));
    await post({value:40,stageIndex:2,message:'DISM RestoreHealth 42.0%'});
    assert.equal(await page.locator('#operationLog .operation-log-percent').innerText(),'42.0%','Repair progress regressed');
    assert.deepEqual(errors,[]);
    fs.writeFileSync(path.join(output,'browser.json'),JSON.stringify({passed:true,heartbeats:120,viewports:[1920,1280,760],checks:['one live row per phase','WHQL remains active','reported percentage','unknown progress','quiet activity state','failure never reaches 100','trim running state','repair regression'],realNativeConnection:false},null,2));
    console.log('PASS: GPU progress, 120 coalesced heartbeats, quiet/unknown/failure states, three window sizes, and DISM regression. Native messages mocked.');
  } finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1;});
