const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const crypto = require('node:crypto');
const cp = require('node:child_process');
const assert = require('node:assert/strict');
const { once } = require('node:events');
const deps = process.env.TAC9_NODE_MODULES ? path.resolve(process.env.TAC9_NODE_MODULES) + path.sep : '';
const project = path.resolve(__dirname, '..');
const workspace = path.resolve(project, '../..');
const ffmpeg = path.join(workspace, 'tools/video-inspection/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe');
const renderWidth = 3840, renderHeight = 2160, fps = 60, waitTime = 3.5;
const giftIds=['claret','evergreen','tartan'];
const timelineFrames=c=>c.idle?480:c.gift?288:591;
const takeName=c=>c.christmas?(c.idle?'christmas-idle':c.gift?'christmas-pick-'+c.gift:'christmas-startup'):(c.idle?'honey-idle-slow':'honey-startup');
const mime = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp', '.glb': 'model/gltf-binary' };

function options(argv) {
  const result = {
    ui: path.join(project, 'build/v3/payload/TaC9/PremiumUI'),
    out: path.join(project, 'src/honey-assets'),
    heights: [1080], idle: false, overwrite: false, frames: null, frame: null, allowSoftware: false, browserExecutable: null, verifyCapture: false,
  };
  for (let index = 0; index < argv.length; index++) {
    const arg = argv[index];
    if (arg === '--christmas') result.christmas = true;
    else if (arg === '--snow-study') result.snowStudy = true;
    else if (arg === '--gift-study') result.giftStudy = true;
    else if (arg === '--gift-model') result.giftModel = true;
    else if (arg === '--model') result.model = true;
    else if (arg === '--emblem') result.emblem = true;
    else if (arg === '--idle') result.idle = true;
    else if (arg === '--overwrite') result.overwrite = true;
    else if (arg === '--allow-software') result.allowSoftware = true;
    else if (arg === '--verify-capture') result.verifyCapture = true;
    else if (arg === '--help') result.help = true;
    else {
      assert.ok(['--ui-root', '--output-dir', '--height', '--frames', '--frame', '--browser-executable','--letter-style','--turntable','--gift-passes','--gift'].includes(arg), 'Unknown option: ' + arg);
      const value = argv[++index];
      assert.ok(value && !value.startsWith('--'), 'Missing value for ' + arg);
      if (arg === '--ui-root') result.ui = path.resolve(value);
      if (arg === '--output-dir') result.out = path.resolve(value);
      if (arg === '--browser-executable') result.browserExecutable = path.resolve(value);
      if (arg === '--letter-style') {assert.ok(['ruby','candy'].includes(value));result.letterStyle=value;}
      if (arg === '--turntable') result.turntable=fs.realpathSync(value);
      if (arg === '--gift-passes') result.giftPasses=fs.realpathSync(value);
      if (arg === '--gift'){assert.ok(giftIds.includes(value),'Choose claret, evergreen or tartan');result.gift=value;}
      if (arg === '--height') {
        assert.ok(['1080', '1440', '2160', 'both', 'all'].includes(value), 'Choose 1080, 1440, 2160, both, or all');
        result.heights = value === 'all' ? [1080, 1440, 2160] : value === 'both' ? [1080, 1440] : [Number(value)];
      }
      if (arg === '--frames' || arg === '--frame') {
        assert.match(value, /^\d+$/, arg + ' must be an integer');
        result[arg === '--frames' ? 'frames' : 'frame'] = Number(value);
      }
    }
  }
  assert.ok(result.frame === null || result.frames === null, 'Use either --frame or --frames');
  assert.ok(!(result.gift&&result.idle),'Idle shows all three closed presents');
  const total = timelineFrames(result);
  assert.ok(result.frames === null || (result.frames > 0 && result.frames <= total), '--frames is outside the animation');
  assert.ok(result.frame === null || (result.frame >= 0 && result.frame < total), '--frame is outside the animation');
  return result;
}

function outputFiles(config, height) {
  const base=takeName(config);
  const suffix = config.frames !== null && config.frames !== timelineFrames(config) ? '-preview-' + config.frames + 'frames' : '';
  const movie = path.join(config.out, base + '-' + height + 'p60' + suffix + '.mp4');
  return {
    height, width: height * 16 / 9, movie,
    temporary: movie.replace(/\.mp4$/, '.partial-' + process.pid + '.mp4'),
    metadata: path.join(config.out, base + (height === 1080 ? '' : '-' + height + 'p') + suffix + '-video.json'),
    poster: path.join(config.out, (config.christmas ? 'christmas' : 'honey') + '-startup-poster' + (height === 1080 ? '' : '-' + height) + suffix + '.jpg'),
  };
}

function assertWritable(file, overwrite) {
  assert.ok(overwrite || !fs.existsSync(file), 'Existing output will not be overwritten without --overwrite: ' + file);
}

function makeServer(root, vendor, turntable,couponArt,giftPasses) {
  return http.createServer((req, res) => {
    try {
      const url = decodeURIComponent(new URL(req.url, 'http://local').pathname);
      if(vendor&&['/christmas-claim-room.webp','/christmas-claim-lights.webp','/christmas-claim-star.webp'].includes(url)){
        res.setHeader('Content-Type','image/webp');
        fs.createReadStream(path.join(workspace,'design-mockups/tac9-blender-ui-test/assets',url.slice(1))).pipe(res);return;
      }
      if(couponArt && url==='/christmas-coupon.webp'){
        res.setHeader('Content-Type','image/webp');
        res.end(couponArt);
        return;
      }
      const vendorRequest = vendor && url.startsWith('/vendor/');
      const tableRequest = turntable && url.startsWith('/turntable/');
      const giftRequest=giftPasses&&url.startsWith('/gift-passes/');
      const base = vendorRequest ? vendor : tableRequest ? turntable : giftRequest?giftPasses:root;
      const requestPath=vendorRequest?url.slice('/vendor'.length):tableRequest?url.slice('/turntable'.length):giftRequest?url.slice('/gift-passes'.length):url;
      const requested = path.resolve(base, '.' + requestPath);
      if (!requested.startsWith(base + path.sep) || !fs.existsSync(requested)) { res.writeHead(404); res.end(); return; }
      const file = fs.realpathSync(requested);
      if (!file.startsWith(base + path.sep) || !fs.statSync(file).isFile()) { res.writeHead(404); res.end(); return; }
      res.setHeader('Content-Type', mime[path.extname(file)] || 'application/octet-stream');
      fs.createReadStream(file).on('error', () => res.destroy()).pipe(res);
    } catch { res.writeHead(400); res.end(); }
  });
}

function encoderArgs(outputs, christmas) {
  const args = ['-hide_banner', '-loglevel', 'warning', '-filter_complex_threads', '3', '-f', 'image2pipe', '-threads', '2', '-vcodec', 'png', '-framerate', String(fps), '-i', 'pipe:0'];
  if (outputs.length > 1) {
    const split = '[0:v]split=' + outputs.length + outputs.map(o => '[source' + o.height + ']').join('');
    const scales = outputs.map(o => '[source' + o.height + ']' +
      (o.height === renderHeight ? 'null' : 'scale=' + o.width + ':' + o.height + ':flags=lanczos') + '[v' + o.height + ']');
    args.push('-filter_complex', [split, ...scales].join(';'));
  }
  for (const output of outputs) {
    if (outputs.length > 1) args.push('-map', '[v' + output.height + ']');
    else args.push('-vf', 'scale=' + output.width + ':' + output.height + ':flags=lanczos');
    args.push('-an', '-c:v', 'libx264', '-threads', '6', '-preset', 'slow', '-crf', christmas?'17':'15');
    if(christmas){
      const maxMbps={1080:16,1440:28,2160:50}[output.height];
      args.push('-profile:v','high','-refs','3','-bf','2','-g','60','-keyint_min','60','-sc_threshold','0',
        '-maxrate',maxMbps+'M','-bufsize',2*maxMbps+'M');
    }
    args.push('-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-y', output.temporary);
  }
  return args;
}

async function main() {
  const config = options(process.argv.slice(2));
  if (config.help) {
    console.log([
      'Export-Honey-Video.cjs [--ui-root <staged scene>] [--output-dir <directory>] [--height 1080|1440|2160|both|all]',
      '  [--idle] [--frame N | --frames N] [--overwrite] [--browser-executable <Chromium executable>] [--verify-capture]',
      '  --christmas --turntable <Cycles ornament directory> --gift-passes <Cycles gift directory>',
      '  --christmas --emblem --turntable <Cycles ornament directory>',
      '  --christmas --gift-model, --model, --snow-study or --gift-study',
      'The full film uses 3840×2160 hardware rendering at 60 frames per second. Smaller tiers use Lanczos downsampling.'
    ].join('\n'));
    return;
  }
  const { chromium } = require(deps + 'playwright');
  const sharp = require(deps + 'sharp');
  const ui = fs.realpathSync(config.christmas ? path.join(project,'src/christmas-studio') : config.ui);
  if (config.christmas && !process.argv.includes('--output-dir')) config.out = path.join(project,'src/christmas-media');
  assert.ok(!(config.emblem || config.model) || config.christmas, 'Isolated emblem and model exports are available for the Christmas ornament');
  if (!config.christmas) assert.ok(fs.existsSync(path.join(ui, 'honey-splash/splash.js')), '--ui-root must contain the staged 3D honey-splash scene, not the production video player');
  assert.ok(fs.existsSync(ffmpeg), 'FFmpeg is missing');
  const totalFrames=timelineFrames(config);
  const needsPoster=config.christmas?config.idle:!config.idle;
  const frameCount = config.frames ?? totalFrames;
  const preview = frameCount !== totalFrames;
  const tableMeta=config.turntable && JSON.parse(fs.readFileSync(path.join(config.turntable,'turntable.json'),'utf8'));
  const backdropDigest=config.christmas&&!config.emblem&&!config.snowStudy&&!config.model?crypto.createHash('sha256').update(fs.readFileSync(path.join(ui,'christmas-gift-tree-4k.webp'))).digest('hex'):undefined;
  const couponArt=config.christmas?fs.readFileSync(path.join(workspace,'design-mockups/tac9-blender-ui-test/assets/christmas-coupon.webp')):null;
  let finale;
  if(config.christmas&&config.gift){
    const digest=crypto.createHash('sha256');
    for(const name of ['christmas-claim-room.webp','christmas-claim-lights.webp','christmas-claim-star.webp'])digest.update(name).update(fs.readFileSync(path.join(workspace,'design-mockups/tac9-blender-ui-test/assets',name)));
    finale={startsAt:1.23,fullAt:2.80,starAt:3.10,homeAt:3.55,artworkDigest:digest.digest('hex')};
  }
  let artworkDigest,giftArtworkDigest;
  if(config.giftPasses&&config.frame===null&&!config.giftStudy&&!preview){
    const m=JSON.parse(fs.readFileSync(path.join(config.giftPasses,'gifts.json'),'utf8'));
    const digest=crypto.createHash('sha256').update(JSON.stringify(m));
    for(let i=0;i<m.gifts.length;i++)for(let n=0;n<m.frames;n++){
      const rel=i+'/pose-'+String(n).padStart(2,'0')+'.png';digest.update(rel).update(fs.readFileSync(path.join(config.giftPasses,rel)));
    }
    giftArtworkDigest=digest.digest('hex');
  }
  if(tableMeta){
    assert.equal(tableMeta.renderer,'Blender Cycles');
    assert.equal(tableMeta.palette,'candy-cane');
    assert.equal(config.letterStyle||'candy','candy');
    assert.match(tableMeta.maskPattern,/^masks\/mask-\{index:04d\}Snow\.png$/);
    if(!config.emblem&&!config.snowStudy&&!config.giftStudy&&!config.giftModel&&config.frame===null&&!preview){
      const digest=crypto.createHash('sha256');
      digest.update(JSON.stringify(tableMeta));
      for(let i=0;i<tableMeta.count;i++){
        const idx=String(i).padStart(4,'0');
        for(const rel of ['frame-'+idx+'.png',tableMeta.maskPattern.replace('{index:04d}',idx)]){
          const input=fs.readFileSync(path.join(config.turntable,rel));
          assert.ok(input.length>200,'Empty Blender frame or occlusion matte: '+rel);
          digest.update(rel).update(input);
        }
      }
      artworkDigest=digest.digest('hex');
    }
  }
  const outputs = config.heights.map(height => outputFiles(config, height));
  const frameBase=takeName(config)+'-frame-'+String(config.frame).padStart(5,'0');
  const framePaths = [path.join(config.out, frameBase + '-render2160.png'), ...outputs.map(output => path.join(config.out, frameBase + '-' + output.height + 'p.png')), path.join(config.out, frameBase + '.json')];
  if (config.frame !== null) for (const file of framePaths) assertWritable(file, config.overwrite);
  else if (!config.emblem && !config.model && !config.giftModel && !config.snowStudy && !config.giftStudy) for (const output of outputs) {
    if(config.christmas&&!preview)assert.ok(config.idle||config.gift,'A Christmas release cut needs an explicit present or --idle');
    for (const file of [output.movie, output.metadata, output.temporary, ...(needsPoster ? [output.poster] : [])]) assertWritable(file, config.overwrite);
  }
  const backdropSource = path.join(ui, 'honey-splash/assets/honeycomb-clean-v3.png');
  const backdropDestination = path.join(config.out, 'honey-startup-backdrop.png');
  if (!config.christmas && !config.idle && config.frame === null && fs.existsSync(backdropDestination) && !config.overwrite) {
    assert.ok(fs.readFileSync(backdropSource).equals(fs.readFileSync(backdropDestination)), 'Existing backdrop differs; use --overwrite explicitly');
  }
  fs.mkdirSync(config.out, { recursive: true });
  const server = makeServer(ui, config.christmas ? fs.realpathSync(path.join(workspace,'design-mockups/tac9-honey-globe-splash/assets/three')) : null,config.turntable,couponArt,config.giftPasses);
  let browser, encoder;
  const startedAt = Date.now();
  await new Promise((resolve, reject) => { server.once('error', reject); server.listen(0, '127.0.0.1', resolve); });
  try {
    // Full Chromium uses the new headless compositor; headless-shell can silently
    // select SwiftShader and turn a short offline export into a software benchmark.
    browser = await chromium.launch({ headless: true, ...(config.browserExecutable ? { executablePath: config.browserExecutable } : { channel: 'chromium' }), args: ['--use-angle=d3d11'] });
    const page = await browser.newPage({ viewport: { width: renderWidth, height: renderHeight }, deviceScaleFactor: 1 });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('console', message => { if (message.type() === 'error') errors.push(message.text()); });
    const sceneUrl = config.christmas ? '/index.html?letterStyle='+(config.letterStyle||'candy')+(config.emblem||config.snowStudy?'&emblem=1':'')+(config.turntable?'&photographed=1':'')+(config.giftStudy?'&giftStudy=1':'')+(config.giftPasses?'&giftPasses=1':'')+(config.idle?'&choices=1':config.gift?'&pick='+config.gift:'') : '/honey-splash/index.html?suite=1&test=1&export=1';
    await page.goto('http://127.0.0.1:' + server.address().port + sceneUrl);
    await page.waitForFunction(() => window.TaC9HoneySplash?.state.ready, null, { timeout: 60000 });
    const initial = await page.evaluate(() => {
      const canvas = document.getElementById('scene');
      const gl = canvas.getContext('webgl2');
      const debug = gl?.getExtension('WEBGL_debug_renderer_info');
      return {
        state: window.TaC9HoneySplash.state, canvasWidth: canvas.width, canvasHeight: canvas.height,
        idleFrame: typeof window.__honeyScene?.idleFrame,
        webgl: {
          vendor: debug ? gl.getParameter(debug.UNMASKED_VENDOR_WEBGL) : null,
          renderer: debug ? gl.getParameter(debug.UNMASKED_RENDERER_WEBGL) : null,
          version: gl?.getParameter(gl.VERSION) ?? null,
        },
      };
    });
    assert.equal(initial.state.failed, false, '3D scene entered its fallback');
    assert.deepEqual(initial.state.errors, []);
    if(backdropDigest)assert.equal(initial.state.backdropDigest,backdropDigest,'Rendered room differs from its source photograph');
    if(finale)assert.equal(initial.state.finaleArtworkDigest,finale.artworkDigest,'Selected gift missed the photographic Christmas finale');
    if(config.gift&&!config.giftStudy)assert.equal(await page.evaluate(()=>performance.getEntriesByType('resource').some(r=>r.name.endsWith('/christmas-coupon.webp'))),false,'The selected gift film loaded the Home coupon');
    assert.equal(initial.canvasWidth, renderWidth, 'Source must enable full-resolution offline rendering with export=1');
    assert.equal(initial.canvasHeight, renderHeight);
    assert.equal(initial.idleFrame, 'function');
    const softwareRendering = !initial.webgl.renderer || /swiftshader|llvmpipe|software|microsoft basic render/i.test(initial.webgl.renderer);
    assert.ok(config.allowSoftware || !softwareRendering, 'Hardware WebGL was not confirmed; export stopped before rendering. Renderer: ' + initial.webgl.renderer);
    const rendererInfo = { ...initial.webgl, softwareRendering, browserVersion: browser.version(), browserChannel: config.browserExecutable ? 'custom-chromium' : 'chromium', browserExecutable: config.browserExecutable, requestedAngleBackend: 'd3d11' };
    await page.evaluate(() => document.fonts.ready);
    const captureSession = await page.context().newCDPSession(page);
    const initializationMilliseconds = Date.now() - startedAt;
    const captureTimings = [];
    const giftOpenTimes=[];
    let giftsClosedDuringWait=true,couponLeftGiftAt=null,couponCenteredAt=null;
    let captureVerification = null;
    const benchmark = () => ({ initializationMilliseconds, elapsedMilliseconds: Date.now() - startedAt, capturedFrames: captureTimings.length, averageCaptureMilliseconds: captureTimings.length ? Math.round(captureTimings.reduce((sum, value) => sum + value, 0) / captureTimings.length) : 0, losslessCaptureOptimizedForSpeed: true, captureVerification });
    console.log('Verified offline renderer: ' + JSON.stringify(rendererInfo));
    if(config.giftModel){
      const data=await page.evaluate(()=>window.exportChristmasGifts());
      fs.writeFileSync(path.join(config.out,'christmas-gifts.glb'),Buffer.from(data.glb,'base64'));
      fs.writeFileSync(path.join(config.out,'gift-registration.json'),JSON.stringify(data.manifest,null,2));
      return;
    }
    if(config.snowStudy){
      assert.ok(tableMeta,'Interior snow verification requires the Cycles sequence and material masks.');
      await require('./Record-Christmas-Snow.cjs')(page,sharp,ffmpeg,config.out);
      assert.deepEqual(errors,[]);return;
    }
    if(config.giftStudy){
      await require('./Test-Christmas-Coupon-Depth.cjs')(page,sharp,config.out,ffmpeg,config.gift);
      assert.deepEqual(errors,[]);return;
    }
    if(config.model) {
      const target=path.join(config.out,'christmas-ornament.glb');
      assertWritable(target,config.overwrite);
      const encoded=await page.evaluate(()=>window.exportChristmasOrnament());
      fs.writeFileSync(target,Buffer.from(encoded,'base64'));
      return;
    }
    if (config.emblem) {
      await page.setViewportSize({width:1800,height:1800});
      await page.evaluate(()=>window.TaC9HoneySplash.seek(0));
      const pixels=await page.screenshot({omitBackground:true});
      const icon=await sharp(pixels).trim({background:'#00000000',threshold:8}).resize(744,744,{fit:'contain',background:'#00000000'}).extend({top:12,bottom:12,left:12,right:12,background:'#00000000'}).png().toBuffer();
      const webp=path.join(config.out,'christmas-emblem.webp'),ico=path.join(config.out,'christmas-emblem.ico');
      for(const dest of [webp,ico])assertWritable(dest,config.overwrite);
      await sharp(icon).webp({quality:96,alphaQuality:100}).toFile(webp);
      const sizes=[16,24,32,48,64,128,256];
      const pngs=await Promise.all(sizes.map(size=>sharp(icon).resize(size,size,{kernel:'lanczos3'}).png().toBuffer()));
      const header=Buffer.alloc(6+16*sizes.length);header.writeUInt16LE(1,2);header.writeUInt16LE(sizes.length,4);
      let offset=header.length;
      sizes.forEach((size,i)=>{
        const at=6+16*i; header[at]=header[at+1]=size%256;
        header.writeUInt16LE(1,at+4);header.writeUInt16LE(32,at+6);header.writeUInt32LE(pngs[i].length,at+8);header.writeUInt32LE(offset,at+12);
        offset+=pngs[i].length;
      });
      fs.writeFileSync(ico,Buffer.concat([header,...pngs]));
      return;
    }
    const renderFrame = async frame => {
      const captureStarted = Date.now();
      const state = await page.evaluate(async ({ idle, frame, totalFrames, fps }) => {
        if (idle) await window.__honeyScene.idleFrame(frame / totalFrames);
        else await window.TaC9HoneySplash.seek(frame / fps);
        return window.TaC9HoneySplash.state;
      }, { idle: config.idle, frame, totalFrames, fps });
      assert.equal(state.failed, false, '3D renderer failed at frame ' + frame);
      assert.deepEqual(state.errors, [], '3D scene errors at frame ' + frame);
      if(config.christmas&&state.giftAction){
        const {openness,couponProgress}=state.giftAction;
        if((config.idle||frame/fps<=(config.gift?.45:waitTime))&&(openness.some(v=>v>0)||couponProgress>0))giftsClosedDuringWait=false;
        openness.forEach((v,i)=>{if(v>0&&giftOpenTimes[i]===undefined)giftOpenTimes[i]=frame/fps;});
        if(couponProgress>0&&couponLeftGiftAt===null)couponLeftGiftAt=frame/fps;
        if(couponProgress===1&&couponCenteredAt===null)couponCenteredAt=frame/fps;
      }
      assert.deepEqual(errors, [], 'Browser errors at frame ' + frame);
      // These lossless frames are piped straight into FFmpeg, so spending time
      // compressing an intermediate PNG saves no disk space or final-video size.
      const screenshot = await captureSession.send('Page.captureScreenshot', {
        format: 'png', fromSurface: true, captureBeyondViewport: false, optimizeForSpeed: true,
        clip: { x: 0, y: 0, width: renderWidth, height: renderHeight, scale: 1 },
      });
      const pixels = Buffer.from(screenshot.data, 'base64');
      captureTimings.push(Date.now() - captureStarted);
      if (config.verifyCapture && captureVerification === null) {
        const reference = await page.screenshot({ type: 'png', animations: 'allow' });
        const [optimizedPixels, standardPixels] = await Promise.all([sharp(pixels).ensureAlpha().raw().toBuffer(), sharp(reference).ensureAlpha().raw().toBuffer()]);
        captureVerification = { identicalRgbaPixels: optimizedPixels.equals(standardPixels), comparedBytes: optimizedPixels.length };
        assert.equal(captureVerification.identicalRgbaPixels, true, 'Optimized capture pixels differ from the standard screenshot');
      }
      return pixels;
    };
    if (config.frame !== null) {
      const pixels = await renderFrame(config.frame);
      fs.writeFileSync(framePaths[0], pixels);
      for (const [index, output] of outputs.entries()) await sharp(pixels).resize(output.width, output.height, { kernel: 'lanczos3' }).png().toFile(framePaths[index + 1]);
      const result = { frame: config.frame, idle: config.idle, totalFrames, fps, renderWidth, renderHeight, renderer: rendererInfo, benchmark: benchmark(), outputHeights: config.heights, productionCamera: true, sourceErrors: errors, files: framePaths.slice(0, -1) };
      fs.writeFileSync(framePaths.at(-1), JSON.stringify(result, null, 2));
      console.log(JSON.stringify(result));
      return;
    }
    encoder = cp.spawn(ffmpeg, encoderArgs(outputs,config.christmas), { windowsHide: true, stdio: ['pipe', 'ignore', 'pipe'] });
    let diagnostic = '';
    encoder.stderr.on('data', data => { diagnostic = (diagnostic + data.toString()).slice(-16000); });
    encoder.stdin.on('error', () => {});
    const exited = new Promise(resolve => {
      encoder.once('error', error => resolve({ error }));
      encoder.once('close', code => resolve({ code }));
    });
    for (let frame = 0; frame < frameCount; frame++) {
      const pixels = await renderFrame(frame);
      assert.equal(encoder.exitCode, null, 'Movie encoder stopped early: ' + diagnostic);
      if (!encoder.stdin.write(pixels)) await Promise.race([
        once(encoder.stdin, 'drain'),
        exited.then(result => { throw new Error('Movie encoder stopped: ' + (result.error?.message || diagnostic)); }),
      ]);
      if (frame % 60 === 0) console.log('Rendered ' + frame + '/' + frameCount + ' frames at 3840x2160 for ' + config.heights.join('p / ') + 'p output');
    }
    encoder.stdin.end();
    const exit = await exited;
    assert.ok(!exit.error && exit.code === 0, 'Movie encoder failed: ' + (exit.error?.message || diagnostic));
    assert.deepEqual(errors, []);
    if (needsPoster) {
      const poster = await renderFrame(0);
      for (const output of outputs) await sharp(poster).resize(output.width, output.height, { kernel: 'lanczos3' }).jpeg({ quality: 98, chromaSubsampling: '4:4:4' }).toFile(output.poster);
      if (!config.christmas && (config.overwrite || !fs.existsSync(backdropDestination))) fs.copyFileSync(backdropSource, backdropDestination);
    }
    if(config.christmas&&!preview){
      assert.ok(giftsClosedDuringWait,'A present opened before native readiness');
      if(config.idle){assert.deepEqual(giftOpenTimes,[]);assert.equal(couponLeftGiftAt,null);}
      else{
        assert.deepEqual(giftIds.filter((_,i)=>giftOpenTimes[i]!==undefined),[config.gift],'A different box opened');
        assert.ok(Math.abs(giftOpenTimes[giftIds.indexOf(config.gift)]-.45)<=1/fps+.0001,'Gift opening missed its cue');
        assert.equal(couponLeftGiftAt,null,'A full coupon appeared in the gift film');
        assert.equal(couponCenteredAt,null);
      }
    }
    for (const output of outputs) {
      assertWritable(output.movie, config.overwrite);
      fs.renameSync(output.temporary, output.movie);
      const result = {
        ...(finale?{finale,awardSurface:'home'}:{}),
        ...(config.christmas ? {scene:'christmas',inlay:config.letterStyle||'candy',ornamentRenderer:config.turntable?'Blender Cycles turntable':'WebGL studio',backdropDigest,couponDigest:null,claimCode:null,selectedGift:config.gift||null,openedGifts:giftIds.filter((_,i)=>giftOpenTimes[i]!==undefined),giftsClosedDuringWait,giftOpenTimes:config.idle?[]:[.45],observedGiftOpenTimes:giftOpenTimes.filter(x=>x!==undefined),couponLeftGiftAt,couponCenteredAt,...(config.giftPasses?{giftRenderer:'Blender Cycles gift passes',giftArtworkDigest}:{}),...(tableMeta?{angularSamples:tableMeta.count,turntableResolution:tableMeta.width,snowBehindLettering:true,artworkDigest}: {})} : {}),
        width: output.width, height: output.height, fps, frames: frameCount, durationSeconds: frameCount / fps,
        renderWidth, renderHeight, renderer: rendererInfo, benchmark: benchmark(), downsampleFilter: output.height === renderHeight ? 'native' : 'Lanczos', crf: config.christmas?17:15, pixelFormat: 'yuv420p', codec: 'H.264',
        singlePlayback: !config.idle, seamlessRotationLoop: config.idle && !preview, waitTime: config.idle ? waitTime : null,
        productionCamera: true, productionReady: !preview, fullTimelineFrames: totalFrames, sourceErrors: errors, bytes: fs.statSync(output.movie).size,
      };
      fs.writeFileSync(output.metadata, JSON.stringify(result, null, 2));
      console.log(JSON.stringify({ ...result, movie: output.movie, metadata: output.metadata }));
    }
  } finally {
    if (encoder && !encoder.killed && encoder.exitCode === null) encoder.kill();
    if (browser) await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
