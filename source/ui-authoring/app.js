import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';

const $ = selector => document.querySelector(selector);
document.body.classList.add('splash-open');
$('#replaySplash').setAttribute('aria-label', 'Replay splash');
// This bundled Lucide version uses the monitor symbol for the graphics workspace.
document.querySelectorAll('[data-lucide="gpu"]').forEach(icon => icon.setAttribute('data-lucide', 'monitor'));
const icons = () => window.lucide?.createIcons();
const traces = window.TaC9SurfaceTrace;
icons();
traces.attach(document);

function setView(view) {
  const id = view === 'gpu' ? 'gpu' : 'overview';
  document.querySelectorAll('.view').forEach(node => { node.hidden = node.id !== id; });
  document.querySelectorAll('[data-view]').forEach(node => {
    node.classList.toggle('active', node.dataset.view === id);
    if (node.dataset.view === id) node.setAttribute('aria-current', 'page');
    else node.removeAttribute('aria-current');
  });
  document.body.classList.remove('sidebar-open');
  $('#menuToggle').setAttribute('aria-expanded', 'false');
  traces.refresh(document);
}
document.querySelectorAll('[data-view]').forEach(button => {
  button.addEventListener('click', () => { location.hash = button.dataset.view; setView(button.dataset.view); });
});
window.addEventListener('hashchange', () => setView(location.hash.slice(1)));
setView(location.hash.slice(1));
$('#menuToggle').addEventListener('click', () => {
  const open = document.body.classList.toggle('sidebar-open');
  $('#menuToggle').setAttribute('aria-expanded', String(open));
});

// Navigation has blue/ice perimeter passes only; ordinary surfaces use the approved dual-color helper.
document.querySelectorAll('.nav-item').forEach(button => {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.classList.add('nav-trace');
  svg.setAttribute('aria-hidden', 'true');
  for (let i = 0; i < 2; i++) svg.append(document.createElementNS(svg.namespaceURI, 'rect'));
  button.append(svg);
  new ResizeObserver(() => {
    const { width, height } = button.getBoundingClientRect();
    if (width < 2 || height < 2) return;
    svg.setAttribute('viewBox', `0 0 ${width} ${height}`);
    svg.querySelectorAll('rect').forEach((rect, index) => {
      Object.entries({ x: .5, y: .5, width: width - 1, height: height - 1, rx: 3.5 }).forEach(([k, v]) => rect.setAttribute(k, v));
      const length = rect.getTotalLength();
      const dash = index ? 5 : 17;
      rect.style.strokeDasharray = `${dash} ${length / 3 - dash}`;
      rect.style.setProperty('--circuit', -length);
    });
  }).observe(button);
});

const operation = $('#operationDialog');
let sessionTimer = 0;
let sessionStarted = 0;
let sessionStep = -1;
let stages = [];
function log(message) {
  const row = document.createElement('div');
  row.className = 'log-row';
  const time = document.createElement('time');
  time.textContent = `00:${String(Math.floor((performance.now() - sessionStarted) / 1000)).padStart(2, '0')}`;
  const span = document.createElement('span');
  span.textContent = message;
  row.append(time, span);
  $('#sessionLog').append(row);
}
function closeSession() {
  clearInterval(sessionTimer);
  operation.classList.remove('running');
  operation.close();
}
function startSession(name) {
  clearInterval(sessionTimer);
  $('#operationTitle').textContent = name;
  $('#sessionDone').textContent = 'Cancel';
  $('#sessionLog').replaceChildren();
  $('#sessionStages').replaceChildren();
  stages = (name.includes('GPU setup') ? ['Request', 'Package', 'Driver', 'Profile', 'Verification'] : ['Request', 'Inventory', 'Checks', 'Report', 'Verification']).map(label => {
    const node = document.createElement('li');
    node.setAttribute('data-tac9-surface-trace', '');
    const title = document.createElement('strong');
    title.textContent = label;
    const state = document.createElement('small');
    state.textContent = 'Queued';
    node.append(title, state);
    $('#sessionStages').append(node);
    return node;
  });
  sessionStarted = performance.now();
  sessionStep = -1;
  operation.classList.add('running');
  operation.showModal();
  traces.attach(operation);
  log('Simulated workflow started. No native commands are executed.');
  function tick() {
    const elapsed = performance.now() - sessionStarted;
    const pct = Math.min(100, Math.floor(elapsed / 65));
    const current = Math.min(4, Math.floor(elapsed / 1300));
    $('#sessionPercent').textContent = `${pct}%`;
    $('#sessionProgress>span').style.width = `${pct}%`;
    $('#sessionProgress').setAttribute('aria-valuenow', pct);
    $('#sessionStatus').textContent = pct === 100 ? 'Simulated result verified' : `${stages[current].querySelector('strong').textContent} in progress`;
    stages.forEach((node, index) => {
      const verified = index < current || pct === 100;
      node.classList.toggle('active', index === current && pct < 100);
      node.classList.toggle('verified', verified);
      node.querySelector('small').textContent = verified ? 'Verified' : index === current ? 'Active' : 'Queued';
    });
    if (current !== sessionStep) {
      if (sessionStep >= 0) log(`${stages[sessionStep].querySelector('strong').textContent}: simulated check passed.`);
      sessionStep = current;
    }
    if (pct === 100) {
      clearInterval(sessionTimer);
      log('Verification complete. Preview session finished; your PC was not changed.');
      operation.classList.remove('running');
      $('#sessionDone').textContent = 'Close';
    }
  }
  tick();
  sessionTimer = setInterval(tick, 100);
}
document.querySelectorAll('[data-operation]').forEach(button => button.addEventListener('click', () => startSession(button.dataset.operation)));
$('#closeOperation').addEventListener('click', closeSession);
$('#sessionDone').addEventListener('click', closeSession);
operation.addEventListener('cancel', closeSession);
operation.addEventListener('close', () => { clearInterval(sessionTimer); operation.classList.remove('running'); });
$('#sessionProgress').setAttribute('role', 'progressbar');
$('#sessionProgress').setAttribute('aria-label', 'Simulated workflow progress');
$('#sessionProgress').setAttribute('aria-valuemin', '0');
$('#sessionProgress').setAttribute('aria-valuemax', '100');

$('#appearanceButton').addEventListener('click', () => $('#appearanceDialog').showModal());
$('#closeAppearance').addEventListener('click', () => $('#appearanceDialog').close());
$('#accentBrightness').addEventListener('input', event => {
  const amount = Number(event.target.value);
  $('#accentValue').textContent = `${amount}%`;
  document.documentElement.style.setProperty('--accent-opacity', amount / 100);
  document.documentElement.style.setProperty('--gold', `hsl(47 50% ${49 + amount * .2}%)`);
});
$('#artworkToggle').addEventListener('change', event => document.documentElement.classList.toggle('no-art', !event.target.checked));
$('#compactToggle').addEventListener('change', event => document.documentElement.classList.toggle('compact', event.target.checked));

const splash = $('#splash');
const canvas = $('#splashCanvas');
let renderer, scene, camera, globe, mixer;
let frame = 0, previousTime = 0, animationTime = 0, renderedFrames = 0;
let paused = false, ready = false, failed = false, visible = true;
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
let targetPointerX = 0, targetPointerY = 0;
function progress(pct, label) {
  $('#splashPercent').textContent = `${pct}%`;
  $('#splashProgress').setAttribute('aria-valuenow', pct);
  $('#splashProgress>span').style.width = `${pct}%`;
  $('#splashStatus').textContent = label;
}
function dismissSplash() {
  document.body.classList.remove('splash-open');
  visible = false;
  splash.classList.add('dismissed');
  splash.setAttribute('aria-hidden', 'true');
  splash.inert = true;
  $('#appShell').inert = false;
  cancelAnimationFrame(frame);
  traces.refresh(document);
  $('#replaySplash').focus({ preventScroll: true });
}
function updatePauseButton() {
  const button = $('#pauseSplash');
  button.setAttribute('aria-label', paused ? 'Resume animation' : 'Pause animation');
  button.title = paused ? 'Resume animation' : 'Pause animation';
  button.replaceChildren();
  const icon = document.createElement('i');
  icon.setAttribute('data-lucide', paused ? 'play' : 'pause');
  button.append(icon);
  splash.classList.toggle('paused', paused);
  icons();
}
function resizeScene() {
  if (!renderer) return;
  const w = canvas.clientWidth, h = canvas.clientHeight;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  const angle = THREE.MathUtils.degToRad(camera.fov / 2);
  // Fit the sphere into the free space above the caption at every aspect ratio.
  const distance = Math.max(2.25 / (Math.sin(angle) * .66), 2.25 / (Math.sin(angle) * camera.aspect * .83));
  camera.position.set(0, .15, distance);
  camera.lookAt(0, 0, 0);
  camera.updateProjectionMatrix();
  if (globe) {
    const visibleHeight = 2 * Math.tan(angle) * distance;
    globe.position.set(0, visibleHeight * (h < 650 ? .10 : .12), 0);
  }
  renderScene();
}
function renderScene() {
  if (!renderer || !ready || !visible) return;
  renderer.render(scene, camera);
  renderedFrames++;
}
function animate(now) {
  if (!visible || document.hidden) return;
  const delta = previousTime ? Math.min(.05, (now - previousTime) / 1000) : 0;
  previousTime = now;
  if (!paused && ready) {
    animationTime += delta;
    // The Blender clip makes a full turn in ten seconds, including the original back logo.
    mixer?.update(delta);
    globe.rotation.x = THREE.MathUtils.lerp(globe.rotation.x, targetPointerY * .045, .025);
    globe.rotation.z = THREE.MathUtils.lerp(globe.rotation.z, -targetPointerX * .025, .025);
    progress(100, 'Globe preview ready');
    renderScene();
  }
  frame = requestAnimationFrame(animate);
}
$('#skipSplash').addEventListener('click', dismissSplash);
$('#replaySplash').addEventListener('click', () => {
  document.body.classList.add('splash-open');
  visible = true;
  paused = false;
  previousTime = 0;
  animationTime = 0;
  mixer?.setTime(0);
  splash.inert = false;
  splash.removeAttribute('aria-hidden');
  splash.classList.remove('dismissed');
  $('#appShell').inert = true;
  updatePauseButton();
  resizeScene();
  cancelAnimationFrame(frame);
  frame = requestAnimationFrame(animate);
  $('#skipSplash').focus({ preventScroll: true });
});
$('#pauseSplash').addEventListener('click', () => { paused = !paused; updatePauseButton(); });
canvas.addEventListener('pointermove', event => {
  targetPointerX = event.clientX / innerWidth * 2 - 1;
  targetPointerY = event.clientY / innerHeight * 2 - 1;
});
canvas.addEventListener('pointerleave', () => { targetPointerX = 0; targetPointerY = 0; });
document.addEventListener('visibilitychange', () => {
  cancelAnimationFrame(frame);
  previousTime = 0;
  if (!document.hidden && visible) frame = requestAnimationFrame(animate);
});
window.addEventListener('resize', resizeScene);

async function loadScene() {
  try {
    progress(5, 'Loading original TaC9 globe');
    renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
    renderer.setPixelRatio(Math.min(devicePixelRatio, 1.5));
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;
    scene = new THREE.Scene();
    camera = new THREE.PerspectiveCamera(36, 1, .1, 100);
    const pmrem = new THREE.PMREMGenerator(renderer);
    const environment = new RoomEnvironment();
    scene.environment = pmrem.fromScene(environment, .05).texture;
    scene.environmentIntensity = .38;
    environment.dispose();
    pmrem.dispose();
    scene.add(new THREE.HemisphereLight(0xddeaff, 0x181b20, 1.15));
    const key = new THREE.DirectionalLight(0xffffff, 2.2);
    key.position.set(-3, 5, 5);
    scene.add(key);
    const rim = new THREE.DirectionalLight(0x4a99f1, 2);
    rim.position.set(-4, 1, -2);
    scene.add(rim);
    const warm = new THREE.DirectionalLight(0xf2cf83, .75);
    warm.position.set(4, 2, 3);
    scene.add(warm);
    const gltf = await new GLTFLoader().loadAsync('./assets/tac9-globe.glb', event => {
      if (event.total) progress(Math.min(90, 10 + Math.round(event.loaded / event.total * 80)), 'Preparing globe materials');
    });
    globe = gltf.scene;
    globe.traverse(object => {
      if (object.isMesh && object.material?.map) object.material.map.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
    });
    scene.add(globe);
    mixer = new THREE.AnimationMixer(globe);
    gltf.animations.forEach(clip => mixer.clipAction(clip).play());
    ready = true;
    resizeScene();
    splash.classList.add('ready');
    $('.splash-poster').hidden = true;
    progress(100, 'Globe preview ready');
    frame = requestAnimationFrame(animate);
  } catch (error) {
    failed = true;
    console.error('Globe preview:', error);
    progress(100, 'Still preview available; 3D is unavailable');
    $('#pauseSplash').disabled = true;
  }
}
loadScene();
Object.defineProperty(window, 'TaC9DesignTest', { value: Object.freeze({
  snapshot: () => ({ ready, failed, paused, visible, renderedFrames, animationTime,
    modelSize: globe ? new THREE.Box3().setFromObject(globe).getSize(new THREE.Vector3()).toArray() : null,
    sessionRunning: operation.classList.contains('running') })
}) });

// Local-only reload signal for the live design session, with no write or native-command endpoint.
let revision;
setInterval(async () => {
  if (document.hidden) return;
  try {
    const response = await fetch('/revision', { cache: 'no-store' });
    if (!response.ok) return;
    const next = await response.text();
    if (revision && revision !== next && !operation.open && !$('#appearanceDialog').open) location.reload();
    revision = next;
  } catch { /* The rendered preview remains usable while the local server restarts. */ }
}, 4000);
