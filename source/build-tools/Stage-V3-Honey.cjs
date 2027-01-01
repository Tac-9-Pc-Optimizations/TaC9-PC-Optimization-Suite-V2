const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');
const acorn = require('./honey-branding/node_modules/acorn');
const htmlParser = require('./honey-branding/node_modules/parse5');
const packages = process.env.TAC9_NODE_MODULES || path.resolve(__dirname, 'node_modules');
const sharp = require(path.join(packages, 'sharp'));
const { PNG } = require(path.join(packages, 'pngjs'));
const { init, parse: imports } = require('../../../tools/tac9-v3-build/node_modules/es-module-lexer');
const project = path.resolve(__dirname, '..');
const workspace = path.resolve(project, '../..');
// Offline exports use an isolated copy of staging, never the customer's app.
const rootArg = process.argv.indexOf('--package-root');
assert.ok(rootArg < 0 || process.argv[rootArg + 1], 'Missing --package-root path');
const packageRoot = rootArg < 0 ? path.join(project, 'build/v3/payload/TaC9') : path.resolve(process.argv[rootArg + 1]);
assert.ok(packageRoot.startsWith(path.join(project, 'build') + path.sep), 'Honey staging must stay inside this project build directory');
const ui = path.join(packageRoot, 'PremiumUI');
const source = path.join(workspace, 'design-mockups/tac9-honey-globe-splash');
const target = path.join(ui, 'honey-splash');
const assets = path.join(target, 'assets');
const records = [];
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
function safe(file) {
  const full = path.resolve(file);
  assert.ok(full.startsWith(packageRoot + path.sep), 'Change outside Suite staging rejected');
  for (let current = full; current !== packageRoot; current = path.dirname(current)) {
    if (fs.existsSync(current)) assert.ok(!fs.lstatSync(current).isSymbolicLink(), 'Linked staging path rejected');
  }
  return full;
}
function copy(from, to) { safe(to); fs.mkdirSync(path.dirname(to), { recursive: true }); fs.copyFileSync(from, to); }
function write(file, value) { safe(file); fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, value); }
function remove(relative) {
  const full = safe(path.join(packageRoot, relative));
  if (!fs.existsSync(full)) return;
  if (fs.statSync(full).isDirectory()) for (const file of fs.readdirSync(full)) remove(path.join(relative, file));
  else records.push({ removed: relative, bytes: fs.statSync(full).size, sha256: hash(full) });
  if (fs.statSync(full).isDirectory()) fs.rmdirSync(full); else fs.unlinkSync(full);
}
function replace(text, before, after) {
  assert.ok(text.includes(before), 'Missing reviewed integration token: ' + before.slice(0, 95));
  return text.replace(before, after);
}
function walk(node, visit) { visit(node); for (const child of node.childNodes || []) walk(child, visit); }
function attr(node, name) { return node.attrs?.find(item => item.name === name)?.value; }
function edits(text, changes) {
  for (const edit of changes.sort((a, b) => b.start - a.start)) text = text.slice(0, edit.start) + edit.text + text.slice(edit.end);
  return text;
}
function inlineScripts(text) {
  const scripts = [];
  walk(htmlParser.parse(text, { sourceCodeLocationInfo: true }), node => {
    if (node.tagName === 'script' && !attr(node, 'src') && attr(node, 'type') !== 'importmap') scripts.push(node);
  });
  return scripts;
}
function externalizeGlobeImages() {
  const file = path.join(ui, 'assets/tac9-globe.glb');
  const original = fs.readFileSync(file);
  assert.equal(original.readUInt32LE(0), 0x46546c67);
  assert.equal(original.readUInt32LE(4), 2);
  assert.equal(original.readUInt32LE(16), 0x4e4f534a);
  const jsonBytes = original.readUInt32LE(12);
  const document = JSON.parse(original.subarray(20, 20 + jsonBytes).toString());
  if (document.images.every(image => image.uri)) return;
  const binHeader = 20 + jsonBytes;
  assert.equal(original.readUInt32LE(binHeader + 4), 0x004e4942);
  const binary = original.subarray(binHeader + 8);
  assert.equal(document.buffers.length, 1);
  const imageViews = new Set(document.images.map(image => image.bufferView));
  const retained = [], data = [], remap = new Map();
  let offset = 0;
  for (const [index, view] of document.bufferViews.entries()) {
    if (imageViews.has(index)) continue;
    assert.equal(view.buffer, 0);
    const content = binary.subarray(view.byteOffset || 0, (view.byteOffset || 0) + view.byteLength);
    assert.equal(content.length, view.byteLength);
    remap.set(index, retained.length);
    retained.push({ ...view, byteOffset: offset });
    data.push(content);
    const padding = (4 - content.length % 4) % 4;
    if (padding) data.push(Buffer.alloc(padding));
    offset += content.length + padding;
  }
  document.images = document.images.map(image => {
    assert.ok(['TaC9_Emblem', 'TaC9_Emblem_Background'].includes(image.name));
    return { name: image.name, uri: image.name + '.png' };
  });
  function remapViews(value) {
    if (!value || typeof value !== 'object') return;
    for (const [key, child] of Object.entries(value)) {
      if (key === 'bufferView') { assert.ok(remap.has(child)); value[key] = remap.get(child); }
      else remapViews(child);
    }
  }
  remapViews(document);
  document.bufferViews = retained;
  document.buffers[0].byteLength = offset;
  const packed = Buffer.concat(data);
  for (const [oldIndex, newIndex] of remap) {
    const before = JSON.parse(original.subarray(20, 20 + jsonBytes).toString()).bufferViews[oldIndex];
    const after = document.bufferViews[newIndex];
    assert.ok(binary.subarray(before.byteOffset || 0, (before.byteOffset || 0) + before.byteLength).equals(packed.subarray(after.byteOffset, after.byteOffset + after.byteLength)), 'Geometry buffer changed');
  }
  const encoded = Buffer.from(JSON.stringify(document));
  const json = Buffer.concat([encoded, Buffer.alloc((4 - encoded.length % 4) % 4, 32)]);
  const header = Buffer.alloc(20), bin = Buffer.alloc(8);
  header.writeUInt32LE(0x46546c67, 0); header.writeUInt32LE(2, 4); header.writeUInt32LE(28 + json.length + packed.length, 8);
  header.writeUInt32LE(json.length, 12); header.writeUInt32LE(0x4e4f534a, 16);
  bin.writeUInt32LE(packed.length, 0); bin.writeUInt32LE(0x004e4942, 4);
  write(file, Buffer.concat([header, json, bin, packed]));
  records.push({ removedEmbeddedImages: [...imageViews].length, geometryBufferViewsVerified: retained.length, savedBytes: original.length - fs.statSync(file).size, replacedWith: document.images.map(image => image.uri) });
}
async function exportCaption() {
  const original = path.join(project, 'src/honey-assets/suite-caption-source.png');
  const png = PNG.sync.read(fs.readFileSync(original));
  let left = png.width, right = 0, top = png.height, bottom = 0, transparent = 0;
  for (let y = 0; y < png.height; y++) for (let x = 0; x < png.width; x++) {
    if (png.data[(y * png.width + x) * 4 + 3] > 25) { left = Math.min(left, x); right = Math.max(right, x); top = Math.min(top, y); bottom = Math.max(bottom, y); }
    else transparent++;
  }
  assert.ok(transparent > png.width * png.height * .5, 'Wordmark must have real alpha');
  const output = path.join(ui, 'assets/honey-caption.png');
  safe(output);
  await sharp(original).extract({ left, top, width: right - left + 1, height: bottom - top + 1 }).extend({ top: 12, bottom: 12, left: 12, right: 12, background: '#0000' }).png().toFile(output);
}
async function stage() {
  const sceneOnly = process.argv.includes('--scene-only');
  assert.ok(!sceneOnly || rootArg >= 0, 'Pass an isolated --package-root for offline scene staging');
  assert.ok(sceneOnly || fs.existsSync(path.join(ui, 'index.html')), 'Run normal Suite staging first');
  fs.mkdirSync(assets, { recursive: true });
  for (const name of ['splash.js', 'splash.css', 'timing.js', 'honey-liquid.js', 'cavity-surface.js', 'source-masks.js', 'viscous-streams.js', 'pendant-forms.js', 'channel-honey.js', 'globe-honey.js', 'glass-honey.js']) copy(path.join(source, name), path.join(target, name));
  for (const name of [
    'design.json', 'honey-premium-cells.json', 'globe-emblem-honey-centered.png', 'globe-suite-artwork.png', 'globe-suite-sockets.png',
    'globe-suite-relief.json', 'globe-suite-drip-underlay.png', 'globe-suite-replacement-mask.png',
    'honey-cell-premium.png', 'syrup-optics.webp',
    'reservoir-cycles.webp', 'honeycomb-clean-v3.png', 'glass-honey-atlas.png'
  ]) copy(path.join(source, 'assets', name), path.join(assets, name));
  const design = JSON.parse(fs.readFileSync(path.join(assets, 'design.json'), 'utf8'));
  copy(path.join(source,'assets/glass-honey-atlas-2160.png'),path.join(assets,'glass-honey-atlas-2160.png'));
  delete design.reference;
  write(path.join(assets, 'design.json'), JSON.stringify(design));
  let runtime = fs.readFileSync(path.join(target, 'splash.js'), 'utf8');
  runtime = replace(runtime, "const native = Boolean(window.chrome?.webview);", "const embedded = params.has('suite');\nconst native = embedded || Boolean(window.chrome?.webview);");
  runtime = replace(runtime, 'let playing = !testMode,', 'let playing = !testMode && !embedded,');
  runtime = replace(runtime, "function notify(command) { window.chrome?.webview?.postMessage({source:'tac9-honey-globe',command}); }", "function notify(command) { const message={source:'tac9-honey-globe',command}; if(embedded)parent.postMessage(message,location.origin);else window.chrome?.webview?.postMessage(message); }");
  runtime = replace(runtime, 'dive*.965', 'dive*(embedded?.35:.965)');
  runtime = replace(runtime, "  destination.style.opacity=String(fade);", "  destination.style.opacity=String(fade);\n  if(embedded&&time>=GLASS_REVEAL_START&&!handoffStarted){handoffStarted=true;notify('reveal-start');}");
  runtime = replace(runtime, 'let hostWaitStarted = 0;', 'let hostWaitStarted = 0, handoffStarted = false;');
  runtime = replace(runtime, 'if(now-hostWaitStarted>6500)', 'if(!embedded&&now-hostWaitStarted>6500)');
  copy(path.join(source,'assets/tac9-globe-studio.glb'),path.join(assets,'tac9-globe-studio.glb'));
  runtime = replace(runtime, 'initialize().catch(fail);', "addEventListener('message',event=>{if(!embedded||event.source!==parent||event.origin!==location.origin||event.data?.source!=='tac9-suite-honey-host')return;const command=event.data.command;if(command==='begin')window.TaC9HoneySplash.play();if(command==='desktop-ready')window.TaC9HoneySplash.desktopReady();if(command==='dispose')window.TaC9HoneySplash.stop();});\ninitialize().catch(fail);");
  write(path.join(target, 'splash.js'), runtime);
  let css = fs.readFileSync(path.join(target, 'splash.css'), 'utf8');
  css += '\nhtml,body,#stage,#destination{background:transparent!important}#controls{display:none!important}\n';
  write(path.join(target, 'splash.css'), css);
  const honeyHTML = fs.readFileSync(path.join(source, 'index.html'), 'utf8');
  const document = htmlParser.parse(honeyHTML, { sourceCodeLocationInfo: true });
  const changes = [];
  walk(document, node => {
    if ((node.tagName === 'script' && attr(node, 'src') === 'assets/lucide.js') || attr(node, 'id') === 'controls') {
      const loc = node.sourceCodeLocation;
      // Controls remain in the DOM for the shared player, but the icon helper is unnecessary.
      if (node.tagName === 'script') changes.push({ start: loc.startOffset, end: loc.endOffset, text: '' });
    }
    if (node.tagName === 'script' && attr(node, 'type') === 'importmap') {
      changes.push({ start: node.sourceCodeLocation.startTag.endOffset, end: node.sourceCodeLocation.endTag.startOffset, text: JSON.stringify({ imports: { three: '../assets/vendor/three/build/three.module.js', 'three/addons/': '../assets/vendor/three/jsm/' } }) });
    }
  });
  write(path.join(target, 'index.html'), edits(honeyHTML, changes));
  await init;
  const visited = new Set();
  function visit(file) {
    if (visited.has(file)) return;
    visited.add(file);
    const [entries] = imports(fs.readFileSync(file, 'utf8'));
    for (const entry of entries) {
      const name = entry.specifier;
      if (!name) continue;
      let next;
      if (name === 'three') next = path.join(source, 'assets/three/build/three.module.js');
      else if (name.startsWith('three/addons/')) next = path.join(source, 'assets/three/jsm', name.slice(13));
      else if (name.startsWith('.')) next = path.resolve(path.dirname(file), name);
      else throw new Error('Unexpected liquid dependency ' + name);
      visit(next);
    }
  }
  visit(path.join(source, 'splash.js'));
  for (const file of visited) if (file.startsWith(path.join(source, 'assets/three') + path.sep)) copy(file, path.join(ui, 'assets/vendor/three', path.relative(path.join(source, 'assets/three'), file)));
  if (sceneOnly) {
    return;
  }
  copy(path.join(project, 'src/honey-startup.js'), path.join(ui, 'splash-startup.js'));
  copy(path.join(project, 'src/honey-startup.css'), path.join(ui, 'honey-startup.css'));
  await exportCaption();
  const traceFile = path.join(project, 'build/v3/prepared/honey-caption-traces.json');
  require('node:child_process').execFileSync(process.env.TAC9_PYTHON || 'python', [
    path.join(__dirname, 'build_trim_traces.py'),
    '--input', path.join(ui, 'assets'), '--output', traceFile, '--pattern', 'honey-caption.png', '--min-edges', '36'
  ]);
  const emblem = path.join(project, 'src/honey-desktop-emblem/classic-hd');
  const oldEmblem = hash(path.join(ui, 'assets/TaC9_Emblem.png'));
  const oldIcon = hash(path.join(packageRoot, 'Assets/TaC9_Launcher_Icon.ico'));
  function updateEmblems(directory) {
    for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
      const full = path.join(directory, entry.name);
      if (entry.isDirectory()) updateEmblems(full);
      else if (/\.(png|ico)$/i.test(entry.name)) {
        const digest = hash(full);
        if (digest === oldEmblem || /^TaC9_Emblem\.png$/i.test(entry.name)) { records.push({ replaced: path.relative(packageRoot, full), oldSHA256: digest }); copy(path.join(emblem, 'TaC9-Suite-Emblem.png'), full); }
        else if (digest === oldIcon || /^TaC9_(?:Launcher_Icon|Opti_App)\.ico$/i.test(entry.name)) { records.push({ replaced: path.relative(packageRoot, full), oldSHA256: digest }); copy(path.join(emblem, 'TaC9-Suite-Desktop.ico'), full); }
      }
    }
  }
  updateEmblems(packageRoot);
  for (const name of ['TaC9_Launcher_Icon.ico', 'TaC9_Opti_App.ico']) {
    assert.equal(hash(path.join(packageRoot, 'Assets', name)), hash(path.join(emblem, 'TaC9-Suite-Desktop.ico')),
      'The native launcher and Suite must use the same classic icon: ' + name);
  }
  assert.equal(hash(path.join(ui, 'assets/TaC9_Emblem.png')), hash(path.join(emblem, 'TaC9-Suite-Emblem.png')));
  externalizeGlobeImages();
  let html = fs.readFileSync(path.join(ui, 'index.html'), 'utf8');
  if (!html.includes('id="bootHoneyFrame"')) {
    let doc = htmlParser.parse(html, { sourceCodeLocationInfo: true });
    let editsToApply = [];
    walk(doc, node => {
      if (attr(node, 'id') === 'bootSplash') {
        const loc = node.sourceCodeLocation;
        const replacement = `<section class="boot-splash honey-splash" id="bootSplash" data-tac9-startup="loading" data-tac9-assembly="waiting" aria-busy="true" aria-label="TaC9 system preparation" aria-live="polite">
<iframe id="bootHoneyFrame" data-src="./honey-splash/index.html?suite=1" title="TaC9 startup scene" tabindex="-1" aria-hidden="true"></iframe>
<div class="honey-static-fallback" aria-hidden="true"></div>
<section id="christmasGiftChoices" aria-label="Choose a Christmas present" hidden>
  <div class="gift-stage">
    <h1 class="gift-prompt">Choose a present</h1>
    <button type="button" data-gift-choice="claret"><span>Burgundy</span></button>
    <button type="button" data-gift-choice="tartan"><span>Tartan</span></button>
    <button type="button" data-gift-choice="evergreen"><span>Evergreen</span></button>
  </div>
  <button type="button" data-gift-skip>Skip and enter Suite</button>
</section>
<div class="boot-center"><div class="honey-caption" data-i18n-skip aria-label="TAC9 SYSTEM PREPARATION"><img src="./assets/honey-caption.png" alt="TAC9 SYSTEM PREPARATION"></div><div class="boot-status" id="bootStatus">Initializing secure runtime...</div></div>
<div class="boot-progress-hud"><div class="boot-progress" role="progressbar" aria-label="System preparation progress" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0" id="bootProgress"><div class="boot-progress-fill" id="bootProgressFill"></div></div><div class="boot-meta"><span id="bootStage">Runtime validation</span><span class="boot-percent" id="bootPercent">0%</span></div></div></section>`;
        editsToApply.push({ start: loc.startOffset, end: loc.endOffset, text: replacement });
      }
      if (node.tagName === 'script' && attr(node, 'src') === './visual-lightning.js') editsToApply.push({ start: node.sourceCodeLocation.startOffset, end: node.sourceCodeLocation.endOffset, text: '' });
      if (node.tagName === 'head') editsToApply.push({ start: node.sourceCodeLocation.endTag.startOffset, end: node.sourceCodeLocation.endTag.startOffset, text: '<link rel="stylesheet" href="./honey-startup.css">\n' });
    });
    html = edits(html, editsToApply);
    for (const script of inlineScripts(html).reverse()) {
      const start = script.sourceCodeLocation.startTag.endOffset, end = script.sourceCodeLocation.endTag.startOffset;
      let code = html.slice(start, end);
      const ast = acorn.parse(code, { ecmaVersion: 'latest', sourceType: 'module' });
      if (code.includes('function finishBoot()')) {
        const first = ast.body.find(n => n.type === 'FunctionDeclaration' && n.id.name === 'createLightningPath');
        const last = ast.body.find(n => n.type === 'FunctionDeclaration' && n.id.name === 'startLightningField');
        assert.ok(first && last);
        const functionEdits = [{ start: first.start, end: last.end, text: '' }];
        const finish = ast.body.find(n => n.type === 'FunctionDeclaration' && n.id.name === 'finishBoot');
        assert.ok(finish);
        functionEdits.push({ start: finish.start, end: finish.end, text: `async function finishBoot() {
if(bootFinished)return;bootFinished=true;
await window.TaC9Splash.ready;
await window.TaC9Splash.revealSuite(document.querySelector('.app'));
window.TaC9Splash.dispose();
document.body.dataset.tac9Reveal='complete';
document.getElementById('bootSplash')?.remove();
if(pendingLicenseOpen)revealLicenseOverlay();
if(document.querySelector('.view.active[data-screen="socials"]')&&window.ensureTaC9SocialSpheres)setTimeout(window.ensureTaC9SocialSpheres,80);
}` });
        for (const node of ast.body) {
          if (node.type === 'ExpressionStatement' && node.expression.type === 'CallExpression' && node.expression.callee.name === 'startLightningField') functionEdits.push({ start: node.start, end: node.end, text: '' });
          if (node.type === 'VariableDeclaration' && node.declarations.length === 1 && ['bootOpeningMinimumMs', 'bootFinalStormMs', 'bootFinalStormHoldMs', 'bootFinalStormFadeMs', 'bootVisualStartedAt'].includes(node.declarations[0].id.name)) functionEdits.push({ start: node.start, end: node.end, text: '' });
        }
        code = edits(code, functionEdits);
      }
      if (code.includes('boot: TaC9Sphere.mountTaC9Sphere')) code = replace(code, "boot: TaC9Sphere.mountTaC9Sphere(document.getElementById('bootEmblem3d'), { textureUrl, speed: 0.00086 }),", '');
      acorn.parse(code, { ecmaVersion: 'latest', sourceType: 'module' });
      html = html.slice(0, start) + code + html.slice(end);
    }
  }
  const trace = JSON.parse(fs.readFileSync(traceFile, 'utf8'))['honey-caption'];
  const captionSource = PNG.sync.read(fs.readFileSync(path.join(ui,'assets/honey-caption.png')));
  const caption = require('./honey-caption-assembly.cjs').createCaption(captionSource,trace);
  const captionLocations = [];
  walk(htmlParser.parse(html,{sourceCodeLocationInfo:true}),node => {
    if (node.tagName === 'div' && (attr(node,'class') || '').split(/\s+/).includes('honey-caption')) captionLocations.push(node.sourceCodeLocation);
  });
  assert.equal(captionLocations.length,1,'Expected a single accessible preparation caption');
  const location = captionLocations[0];
  html = html.slice(0,location.startOffset) + caption + html.slice(location.endOffset);
  write(path.join(ui, 'index.html'), html);
  let visual = fs.readFileSync(path.join(ui, 'visual-upgrades.js'), 'utf8');
  visual = visual.replace("import { createSplashChamber } from './splash-chamber.js';", '');
  visual = visual.replace("const chamber = canvas.id === 'bootEmblem3d' ? createSplashChamber({renderer,scene,camera,canvas,globe,corona}) : null;", 'const chamber = null;');
  write(path.join(ui, 'visual-upgrades.js'), visual);
  const polish = path.join(ui, 'visual-polish.css');
  write(polish, fs.readFileSync(polish, 'utf8').replace(".boot-static-chamber { display:none;position:absolute;inset:0;background:#020406 url('./assets/chamber-poster.png') center/cover no-repeat; }", ''));
  const healthFile = path.join(ui, 'assets/health-center.html');
  if (fs.existsSync(healthFile)) {
    const health = fs.readFileSync(healthFile, 'utf8');
    const removedLinks = [];
    walk(htmlParser.parse(health, { sourceCodeLocationInfo: true }), node => {
      if (node.tagName === 'button' && attr(node, 'data-suite-view') === 'tester') {
        removedLinks.push({ start: node.sourceCodeLocation.startOffset, end: node.sourceCodeLocation.endOffset, text: '' });
      }
    });
    if (removedLinks.length) write(healthFile, edits(health, removedLinks));
  }
  for (const relative of ['PremiumUI/visual-lightning.js', 'PremiumUI/splash-chamber.js', 'PremiumUI/assets/honey-emblem.png', 'PremiumUI/assets/tac9-chamber.glb', 'PremiumUI/assets/chamber-poster.png', 'PremiumUI/assets/splash-poster.png', 'PremiumUI/assets/splash-lightning']) remove(relative);
  assert.ok(!fs.readFileSync(path.join(ui, 'index.html'), 'utf8').includes('bootEmblem3d'));
  write(path.join(packageRoot, 'honey-branding-manifest.json'), JSON.stringify({ revision: 1, splash: 'honey-splash', durationSeconds: 9.85, oldSplashRemoved: true, runtimeWaitPreserved: true, records }, null, 2));
  console.log(JSON.stringify({ staged: true, records: records.length, threeModules: visited.size, caption: 'TAC9 SYSTEM PREPARATION', source: source }));
}
stage().catch(error => { console.error(error); process.exitCode = 1; });
