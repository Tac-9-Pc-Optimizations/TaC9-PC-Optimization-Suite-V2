// Bake the real v113 website ornament, its original cap geometry, the enamel shader,
// lighting and camera. The Suite needs only the transparent, high-density pictures.
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const assert = require('node:assert/strict');
const { chromium } = require(require.resolve('playwright', {
  paths: [__dirname, path.join(process.env.USERPROFILE, '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules')]
}));
const [website, scratch, browserExe, output] = process.argv.slice(2);
const sharp = require(require.resolve('sharp', {
  paths: [__dirname, path.join(process.env.USERPROFILE, '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules')]
}));
const site = path.resolve(website, 'work/v102-christmas-header-production');
const files = ['discord','tiktok','youtube','x','facebook','github'];
const scene = '<style>*{box-sizing:border-box}body{margin:0;background:transparent}.emblem-stage,canvas{width:648px;height:648px;display:block}</style><div class="emblem-stage"><canvas></canvas></div>';
const mime = {'.webp':'image/webp','.js':'application/javascript','.png':'image/png','.jpg':'image/jpeg'};
const serve = http.createServer((req, res) => {
  const route = decodeURIComponent(new URL(req.url,'http://localhost').pathname);
  if (route === '/render') { res.writeHead(200,{'Content-Type':'text/html'});return res.end(scene); }
  const target = route.startsWith('/textures/') ? path.join(scratch,path.basename(route)) : path.resolve(site,'.'+route);
  if ((!target.startsWith(site+path.sep) && !target.startsWith(path.resolve(scratch)+path.sep)) || !fs.existsSync(target)) {
    res.writeHead(404);return res.end();
  }
  res.writeHead(200,{'Content-Type':mime[path.extname(target)] || 'application/octet-stream'});
  fs.createReadStream(target).pipe(res);
});
(async () => {
  await new Promise(done => serve.listen(0,'127.0.0.1',done));
  let browser;
  try {
    const origin='http://127.0.0.1:'+serve.address().port;
    browser=await chromium.launch({headless:true,executablePath:browserExe,args:['--enable-unsafe-swiftshader','--ignore-gpu-blocklist','--use-gl=angle','--use-angle=swiftshader']});
    for (const name of files) {
      const page = await browser.newPage({viewport:{width:648,height:648},deviceScaleFactor:1});
      page.on('pageerror', error => console.error(error.message));
      await page.goto(origin+'/render');
      await page.evaluate(async name => {
        const { mountTaC9Sphere } = await import('/assets/tac9-sphere.js');
        const orb = mountTaC9Sphere(document.querySelector('canvas'), {compact:true,social:false,
          holidayTextureUrl:'/textures/'+name+'-enamel.webp',maxFps:60,decorativeMotion:false});
        orb.setRotation(0);orb.pause();
      }, name);
      await page.waitForFunction(() => document.querySelector('canvas').style.opacity === '1');
      await page.waitForTimeout(250);
      const file=path.resolve(scratch,name+'-front.png');
      await page.screenshot({path:file,omitBackground:true});
      assert(fs.statSync(file).size>26000,'empty bake '+name);
      if (output) {
        fs.mkdirSync(output,{recursive:true});
        await sharp(file).webp({quality:94,alphaQuality:100,effort:6,smartSubsample:true}).toFile(path.join(output,name+'.webp'));
      }
      await page.close();
    }
  } finally {if (browser) await browser.close();serve.close();}
})().catch(error => {console.error(error);process.exitCode=1;});

