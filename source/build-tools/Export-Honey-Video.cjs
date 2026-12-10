const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const cp = require('node:child_process');
const assert = require('node:assert/strict');
const { once } = require('node:events');
const deps = process.env.TAC9_NODE_MODULES ? path.resolve(process.env.TAC9_NODE_MODULES) + path.sep : '';
const project = path.resolve(__dirname, '..');
const workspace = path.resolve(project, '../..');
const ffmpeg = path.join(workspace, 'tools/video-inspection/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe');
const renderWidth = 3840, renderHeight = 2160, fps = 60, waitTime = 3.5;
const mime = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp', '.glb': 'model/gltf-binary' };

function options(argv) {
  const result = {
    ui: path.join(project, 'build/v3/payload/TaC9/PremiumUI'),
    out: path.join(project, 'src/honey-assets'),
    heights: [1080], idle: false, overwrite: false, frames: null, frame: null, allowSoftware: false, browserExecutable: null, verifyCapture: false,
  };
  for (let index = 0; index < argv.length; index++) {
    const arg = argv[index];
    if (arg === '--idle') result.idle = true;
    else if (arg === '--overwrite') result.overwrite = true;
    else if (arg === '--allow-software') result.allowSoftware = true;
    else if (arg === '--verify-capture') result.verifyCapture = true;
    else if (arg === '--help') result.help = true;
    else {
      assert.ok(['--ui-root', '--output-dir', '--height', '--frames', '--frame', '--browser-executable'].includes(arg), 'Unknown option: ' + arg);
      const value = argv[++index];
      assert.ok(value && !value.startsWith('--'), 'Missing value for ' + arg);
      if (arg === '--ui-root') result.ui = path.resolve(value);
      if (arg === '--output-dir') result.out = path.resolve(value);
      if (arg === '--browser-executable') result.browserExecutable = path.resolve(value);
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
  const total = result.idle ? 480 : 591;
  assert.ok(result.frames === null || (result.frames > 0 && result.frames <= total), '--frames is outside the animation');
  assert.ok(result.frame === null || (result.frame >= 0 && result.frame < total), '--frame is outside the animation');
  return result;
}

function outputFiles(config, height) {
  const base = config.idle ? 'honey-idle-slow' : 'honey-startup';
  const suffix = config.frames !== null && config.frames !== (config.idle ? 480 : 591) ? '-preview-' + config.frames + 'frames' : '';
  const movie = path.join(config.out, base + '-' + height + 'p60' + suffix + '.mp4');
  return {
    height, width: height * 16 / 9, movie,
    temporary: movie.replace(/\.mp4$/, '.partial-' + process.pid + '.mp4'),
    metadata: path.join(config.out, base + (height === 1080 ? '' : '-' + height + 'p') + suffix + '-video.json'),
    poster: path.join(config.out, 'honey-startup-poster' + (height === 1080 ? '' : '-' + height) + suffix + '.jpg'),
  };
}

function assertWritable(file, overwrite) {
  assert.ok(overwrite || !fs.existsSync(file), 'Existing output will not be overwritten without --overwrite: ' + file);
}

function makeServer(root) {
  return http.createServer((req, res) => {
    try {
      const requested = path.resolve(root, '.' + decodeURIComponent(new URL(req.url, 'http://local').pathname));
      if (!requested.startsWith(root + path.sep) || !fs.existsSync(requested)) { res.writeHead(404); res.end(); return; }
      const file = fs.realpathSync(requested);
      if (!file.startsWith(root + path.sep) || !fs.statSync(file).isFile()) { res.writeHead(404); res.end(); return; }
      res.setHeader('Content-Type', mime[path.extname(file)] || 'application/octet-stream');
      fs.createReadStream(file).on('error', () => res.destroy()).pipe(res);
    } catch { res.writeHead(400); res.end(); }
  });
}

function encoderArgs(outputs) {
  const args = ['-hide_banner', '-loglevel', 'warning', '-f', 'image2pipe', '-vcodec', 'png', '-framerate', String(fps), '-i', 'pipe:0'];
  if (outputs.length > 1) {
    const split = '[0:v]split=' + outputs.length + outputs.map(o => '[source' + o.height + ']').join('');
    const scales = outputs.map(o => '[source' + o.height + ']' +
      (o.height === renderHeight ? 'null' : 'scale=' + o.width + ':' + o.height + ':flags=lanczos') + '[v' + o.height + ']');
    args.push('-filter_complex', [split, ...scales].join(';'));
  }
  for (const output of outputs) {
    if (outputs.length > 1) args.push('-map', '[v' + output.height + ']');
    else args.push('-vf', 'scale=' + output.width + ':' + output.height + ':flags=lanczos');
    args.push('-an', '-c:v', 'libx264', '-preset', 'slow', '-crf', '15', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-y', output.temporary);
  }
  return args;
}

async function main() {
  const config = options(process.argv.slice(2));
  if (config.help) {
    console.log('Export-Honey-Video.cjs [--ui-root <staged scene>] [--output-dir <directory>] [--height 1080|1440|2160|both|all] [--idle] [--frame N | --frames N] [--overwrite] [--browser-executable <Chromium executable>] [--allow-software] [--verify-capture]\nCaptures 3840x2160 frames with hardware D3D11. The 4K tier uses the original pixels. Smaller tiers use Lanczos downsampling.');
    return;
  }
  const { chromium } = require(deps + 'playwright');
  const sharp = require(deps + 'sharp');
  const ui = fs.realpathSync(config.ui);
  assert.ok(fs.existsSync(path.join(ui, 'honey-splash/splash.js')), '--ui-root must contain the staged 3D honey-splash scene, not the production video player');
  assert.ok(fs.existsSync(ffmpeg), 'FFmpeg is missing');
  const totalFrames = config.idle ? 480 : 591;
  const frameCount = config.frames ?? totalFrames;
  const preview = frameCount !== totalFrames;
  const outputs = config.heights.map(height => outputFiles(config, height));
  const frameBase = (config.idle ? 'honey-idle-slow' : 'honey-startup') + '-frame-' + String(config.frame).padStart(5, '0');
  const framePaths = [path.join(config.out, frameBase + '-render2160.png'), ...outputs.map(output => path.join(config.out, frameBase + '-' + output.height + 'p.png')), path.join(config.out, frameBase + '.json')];
  if (config.frame !== null) for (const file of framePaths) assertWritable(file, config.overwrite);
  else for (const output of outputs) {
    for (const file of [output.movie, output.metadata, output.temporary, ...(config.idle ? [] : [output.poster])]) assertWritable(file, config.overwrite);
  }
  const backdropSource = path.join(ui, 'honey-splash/assets/honeycomb-clean-v3.png');
  const backdropDestination = path.join(config.out, 'honey-startup-backdrop.png');
  if (!config.idle && config.frame === null && fs.existsSync(backdropDestination) && !config.overwrite) {
    assert.ok(fs.readFileSync(backdropSource).equals(fs.readFileSync(backdropDestination)), 'Existing backdrop differs; use --overwrite explicitly');
  }
  fs.mkdirSync(config.out, { recursive: true });
  const server = makeServer(ui);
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
    await page.goto('http://127.0.0.1:' + server.address().port + '/honey-splash/index.html?suite=1&test=1&export=1');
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
    let captureVerification = null;
    const benchmark = () => ({ initializationMilliseconds, elapsedMilliseconds: Date.now() - startedAt, capturedFrames: captureTimings.length, averageCaptureMilliseconds: captureTimings.length ? Math.round(captureTimings.reduce((sum, value) => sum + value, 0) / captureTimings.length) : 0, losslessCaptureOptimizedForSpeed: true, captureVerification });
    console.log('Verified offline renderer: ' + JSON.stringify(rendererInfo));
    const renderFrame = async frame => {
      const captureStarted = Date.now();
      const state = await page.evaluate(({ idle, frame, totalFrames, fps }) => {
        if (idle) window.__honeyScene.idleFrame(frame / totalFrames);
        else window.TaC9HoneySplash.seek(frame / fps);
        return window.TaC9HoneySplash.state;
      }, { idle: config.idle, frame, totalFrames, fps });
      assert.equal(state.failed, false, '3D renderer failed at frame ' + frame);
      assert.deepEqual(state.errors, [], '3D scene errors at frame ' + frame);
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
    encoder = cp.spawn(ffmpeg, encoderArgs(outputs), { windowsHide: true, stdio: ['pipe', 'ignore', 'pipe'] });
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
    if (!config.idle) {
      const poster = await renderFrame(0);
      for (const output of outputs) await sharp(poster).resize(output.width, output.height, { kernel: 'lanczos3' }).jpeg({ quality: 98, chromaSubsampling: '4:4:4' }).toFile(output.poster);
      if (config.overwrite || !fs.existsSync(backdropDestination)) fs.copyFileSync(backdropSource, backdropDestination);
    }
    for (const output of outputs) {
      assertWritable(output.movie, config.overwrite);
      fs.renameSync(output.temporary, output.movie);
      const result = {
        width: output.width, height: output.height, fps, frames: frameCount, durationSeconds: frameCount / fps,
        renderWidth, renderHeight, renderer: rendererInfo, benchmark: benchmark(), downsampleFilter: output.height === renderHeight ? 'native' : 'Lanczos', crf: 15, pixelFormat: 'yuv420p', codec: 'H.264',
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
