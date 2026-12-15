const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const project = path.resolve(__dirname, '..');
const ui = process.env.TAC9_UI_ROOT ? path.resolve(process.env.TAC9_UI_ROOT) : path.resolve(project, '../../design-mockups/tac9-blender-ui-test');
const output = process.env.TAC9_CAPTURE_PATH || path.join(project,'test-artifacts/optimization-guide');
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.png':'image/png', '.jpg':'image/jpeg', '.svg':'image/svg+xml', '.webp':'image/webp', '.woff2':'font/woff2', '.ttf':'font/ttf', '.json':'application/json', '.glb':'model/gltf-binary' };
let checks = 0;
function check(value, message) { assert(value, message); checks++; }
(async () => {
  fs.mkdirSync(output, { recursive:true });
  const browser = await chromium.launch({ headless:true, executablePath:process.env.TAC9_BROWSER_PATH || 'C:/Program Files/BraveSoftware/Brave-Browser/Application/brave.exe' });
  try {
    const page = await browser.newPage({ viewport:{ width:1600, height:1000 } });
    page.setDefaultTimeout(7000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      localStorage.setItem('tac9.suite.appearance.v1','christmas');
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
    const load = (key,data) => deliver({type:'query',key,success:true,data});
    const messages = () => page.evaluate(() => window.testMessages);
    const capture = async name => {
      await page.evaluate(() => document.fonts.ready);
      await page.waitForTimeout(350);
      await page.screenshot({path:path.join(output,name+'.png')});
    };
    await page.evaluate(()=>{ document.getElementById('bootSplash')?.remove(); });
    await deliver({type:'mode',view:'suite',version:'13.0.31.4',runtimeVersion:'13.0.31.4'});
    const results={};
    const metrics=async name=>{
      await page.waitForTimeout(150);
      results[name]=await page.evaluate(()=>{
        const names=new Set(),overflows=new Set(), small=new Set();
        const id = el=> el.id ? '#'+el.id : el.tagName.toLowerCase()+ (el.classList[0]?'.'+el.classList[0]:'');
        const label=el=>id(el.parentNode)+' '+id(el);
        for(const el of document.querySelectorAll('.app :is(.view.active, .sidebar, .titlebar,.statusbar, #workspaceLayer) *, .app .view.active')){
          if(!el.offsetWidth || el.closest('svg,[hidden],.winter-atmosphere,.tac9-surface-trace'))continue;
          const css=getComputedStyle(el);
          if(css.visibility!=='visible' || css.opacity==='0')continue;
          const address=label(el);
          if(el.clientWidth && el.scrollWidth>el.clientWidth+3 && !['auto','scroll'].includes(css.overflowX) && !el.matches('input,select'))overflows.add(address+' +'+(el.scrollWidth-el.clientWidth));
          if(el.clientHeight && el.scrollHeight>el.clientHeight+5 && ['clip','hidden'].includes(css.overflowY) && !el.matches('input,select, .wordmark-trace-host'))overflows.add(address+' height +'+(el.scrollHeight-el.clientHeight));
          if(el.matches('.nav-wordmark'))names.add('sidebar image '+el.height);
          const svg=el.querySelector(':scope > svg.tac9-title-svg');
          if(svg){names.add(address+' SVG'+Math.round(svg.getBoundingClientRect().height));continue;}
          if(![...el.childNodes].some(n=>n.nodeType===3&&n.nodeValue.trim())&&!el.matches('input[type=search],select'))continue;
          const fname=address+' '+parseFloat(css.fontSize);
          names.add(fname);if(parseFloat(css.fontSize)<16)small.add(fname);
        }
        return {names:[...names],overflows:[...overflows],small:[...small]};
      });
    };
    const screens=await page.locator('.nav-button[data-view]').evaluateAll(nodes=>nodes.map(n=>n.dataset.view).filter(v=>v!=='health'));
    for(const width of [1600,1280,1024]){
      await page.setViewportSize({width,height:width===1600?1000:720});
      for(const name of screens){
        await page.locator('.nav-button[data-view="'+name+'"]').click();
        if(name==='mw4-network') await page.evaluate(()=>{for(const id of ['nicAdvancedTools','nicDriverTools','nicSessionOptions']){const el=document.getElementById(id);if(el)el.open=true;}});
        await metrics(width+'-'+name);
        if(name==='mw4-network' && width===1024) {await page.locator('#nicMatchPanel').scrollIntoViewIfNeeded();await capture('network-detail');}
        if((name==='islc' && width===1280)||(name==='suite' && width===1024)) await capture(width+'-'+name);
        if(['suite','cleanup','installer','debloat','gpu','app-updater','mw4-network','home','repair','islc','socials'].includes(name)&&width===1600) await capture('read-'+name);
      }
    }
    fs.writeFileSync(path.join(output,'text-layout.json'),JSON.stringify(results,null,1));
    for (const [screen,result] of Object.entries(results)) {
      check(result.overflows.length === 0, screen+' clips content in '+result.overflows.join(', '));
      check(result.small.length === 0, screen+' has text below 16 px in '+result.small.join(', '));
    }
    check(!errors.length,errors.join('; '));
    check(!(await messages()).some(m=>m.action==='run'),'Browsing cannot run maintenance');
    console.log('Inspected '+Object.keys(results).length+' views without running maintenance.');
  }finally{await browser.close()}
})().catch(err=>{console.error(err);process.exitCode=1;});