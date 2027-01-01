import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { createSplashChamber } from './splash-chamber.js';

const modelUrl = new URL('./assets/tac9-globe.glb?visual=r4-thicker-moving', import.meta.url).href;
const defaultTexture = new URL('./assets/TaC9_Emblem.png', import.meta.url).href;
const instances = new Set();
const textures = new Map();
let modelPromise;
let paused = false;
let animationFrame = 0;

function energyMaterial(object, compact) {
  const tier = object.userData.tac9EnergyTier;
  const blue = object.userData.tac9EnergyColor === 'blue';
  const outer = Boolean(object.userData.tac9EnergyOuter);
  return new THREE.ShaderMaterial({
    name: `TaC9 Blender ${tier}`,
    transparent: true,
    depthWrite: false,
    blending: tier === 'core' ? THREE.NormalBlending : THREE.AdditiveBlending,
    uniforms: {
      uTime: { value: 0 },
      uPhase: { value: Number(object.userData.tac9ArcPhase) || 0 },
      uCore: { value: tier === 'core' ? 1 : 0 },
      uStrength: { value: (tier === 'core' ? 1 : tier === 'halo' ? .68 : .19) * (outer ? 1.4 : compact ? .82 : .9) },
      uBurst: { value: 0 },
      uOuter: { value: outer ? 1 : 0 },
      uColor: { value: new THREE.Color(tier === 'core' ? (blue ? '#79caff' : '#ffda58') : (blue ? '#349eff' : '#f3b539')) }
    },
    vertexShader: `
      uniform float uTime, uPhase, uOuter;
      varying vec3 vNormal;
      varying vec3 vView;
      varying float vAngle;
      void main() {
        vec3 energized = position;
        float angle = atan(position.y, position.x);
        float displacement = sin(angle * 31.0 + uTime * 8.0 + uPhase) * .028 * uOuter;
        energized.xy += normalize(position.xy) * displacement;
        vec4 p = modelViewMatrix * vec4(energized, 1.0);
        vNormal = normalize(normalMatrix * normal);
        vView = -p.xyz;
        vAngle = atan(position.y, position.x);
        gl_Position = projectionMatrix * p;
      }`,
    fragmentShader: `
      uniform float uTime, uPhase, uCore, uStrength, uBurst;
      uniform vec3 uColor;
      varying vec3 vNormal;
      varying vec3 vView;
      varying float vAngle;
      void main() {
        float head = pow(.5 + .5 * sin(vAngle * 3.0 - uTime * 4.2 + uPhase), 4.0);
        float cycle = mod(uTime + uPhase * .17, 3.8);
        float returnStroke = exp(-pow((cycle - 2.7) / .11, 2.0)) + .8 * exp(-pow((cycle - 3.01) / .10, 2.0));
        float pulse = .10 + .90 * head + .55 * returnStroke;
        float facing = pow(abs(dot(normalize(vNormal), normalize(vView))), 1.65);
        float alpha = uStrength * pulse * mix(facing, 1.0, uCore) * (1.0 + uBurst * .32);
        gl_FragColor = vec4(uColor * (1.0 + head * 1.8 + uBurst), clamp(alpha, 0.0, 1.0));
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }`
  });
}

function getModel() {
  modelPromise ||= new GLTFLoader().loadAsync(modelUrl);
  return modelPromise;
}
function getTexture(url) {
  const absolute = new URL(url, location.href).href;
  if (!textures.has(absolute)) {
    textures.set(absolute, new THREE.TextureLoader().loadAsync(absolute).then(texture => {
      texture.colorSpace = THREE.SRGBColorSpace;
      texture.flipY = false;
      texture.anisotropy = 8;
      return texture;
    }));
  }
  return textures.get(absolute);
}
// Only visible, loaded globes participate in this clock. Use one frame request
// for all due canvases, even on high-refresh displays.
const mounts = new Set();
let wakeTimer = 0;
let foreground = true;
function cancelClock() {
  clearTimeout(wakeTimer);
  cancelAnimationFrame(animationFrame);
  wakeTimer = animationFrame = 0;
}
function schedule() {
  if (animationFrame || wakeTimer || document.hidden || !instances.size) return;
  const now = performance.now();
  let next = Infinity;
  for (const instance of instances) next = Math.min(next, instance.due());
  if (!Number.isFinite(next)) return;
  const request = () => {
    wakeTimer = 0;
    animationFrame = requestAnimationFrame(animate);
  };
  // Leave a small scheduling margin without polling through multiple 540 Hz refreshes.
  const wait = next - now - 2.5;
  if (wait > 1) wakeTimer = setTimeout(request, wait);
  else request();
}
function animate(now) {
  animationFrame = 0;
  if (document.hidden) return;
  for (const instance of instances) {
    if (instance.due() <= now + .75) instance.tick(now);
  }
  schedule();
}
function refreshMotion() {
  cancelClock();
  for (const mount of mounts) mount.sync();
  for (const instance of instances) instance.resetClock();
  schedule();
}
document.addEventListener('visibilitychange', refreshMotion);
window.addEventListener('tac9:appearancechange', refreshMotion);
window.addEventListener('blur', () => { foreground = false; refreshMotion(); });
window.addEventListener('focus', () => { foreground = true; refreshMotion(); });

export function setPreviewPaused(value) {
  paused = Boolean(value);
  refreshMotion();
  return paused;
}

// Queue artwork changes until a panel is first shown. A hidden license,
// operation or social card should never need to allocate its own GPU context.
export function mountTaC9Sphere(canvas, options = {}) {
  if (!canvas) return null;
  if (canvas.id === 'bootEmblem3d') return createSphere(canvas, options);
  let view = null, attempted = false, inView = false, stopped = false;
  let rotation = null;
  const config = { ...options };
  const observer = new IntersectionObserver(entries => {
    inView = entries[entries.length - 1].isIntersecting;
    sync();
  });
  function sync() {
    if (stopped) return;
    if (!canvas.isConnected) { stop(); return; }
    const visible = inView && !document.hidden &&
      document.documentElement.dataset.tac9Theme !== 'christmas' &&
      getComputedStyle(canvas).visibility !== 'hidden';
    if (visible && !attempted) {
      attempted = true;
      view = createSphere(canvas, config);
      if (rotation !== null) view?.setRotation(rotation);
    }
    view?.setInView(visible);
  }
  function stop() {
    stopped = true;
    observer.disconnect();
    mounts.delete(mount);
    view?.stop();
  }
  const mount = {
    sync, stop,
    beginIntro() { return view?.beginIntro(); },
    setTextureUrl(url) { if (url) { config.textureUrl = url; view?.setTextureUrl(url); } },
    setRotation(radians) { rotation = radians; view?.setRotation(radians); },
    getRotation() { return view?.getRotation() ?? rotation ?? 0; },
    resume() { rotation = null; view?.resume(); }
  };
  mounts.add(mount);
  observer.observe(canvas);
  return mount;
}

function createSphere(canvas, options) {
  const fallback = canvas.parentElement.querySelector('.sphere-fallback');
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: options.compact ? 'low-power' : 'default' });
  } catch (error) {
    canvas.dataset.tac9Visual = 'still-fallback';
    if (canvas.id === 'bootEmblem3d') window.TaC9Splash.present('fallback');
    console.warn('TaC9 globe: WebGL unavailable; original still artwork retained.', error);
    return null;
  }
  renderer.setClearColor(0x000000, 0);
  renderer.setPixelRatio(Math.min(devicePixelRatio || 1, options.social ? 1.5 : 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.15;

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(33, 1, .1, 50);
  const pmrem = new THREE.PMREMGenerator(renderer);
  const room = new RoomEnvironment();
  const environment = pmrem.fromScene(room, .02);
  scene.environment = environment.texture;
  scene.environmentIntensity = .32;
  room.dispose();
  pmrem.dispose();
  scene.add(new THREE.HemisphereLight(0xe7f0ff, 0x181b20, 1.7));
  const key = new THREE.DirectionalLight(0xffffff, .85);
  key.position.set(-3, 5, 5);
  scene.add(key);
  const blue = new THREE.DirectionalLight(0x4a99f1, 1.8);
  blue.position.set(-4, 1, -2);
  scene.add(blue);
  const gold = new THREE.DirectionalLight(0xf2cf83, .6);
  gold.position.set(4, 2, 3);
  scene.add(gold);

  const globe = new THREE.Group();
  globe.scale.setScalar(.5);
  scene.add(globe);
  const corona = new THREE.Group();
  corona.scale.setScalar(.5);
  scene.add(corona);
  const chamber = canvas.id === 'bootEmblem3d' ? createSplashChamber({renderer,scene,camera,canvas,globe,corona}) : null;
  const materials = [];
  const faces = [];
  const energyMaterials = [];
  let stopped = false, loaded = false, intersecting = true;
  let lastTime = 0, nextFrame = 0, elapsed = 0, frames = 0;
  let manualRotation = null, textureRevision = 0;
  let chosenTexture = options.textureUrl || defaultTexture;
  const decorative = options.social || canvas.id === 'titleEmblem3d';
  const interval = 1000 / (options.maxFps || (decorative ? 30 : 60));
  const speed = Math.abs(options.speed || (options.compact ? .00056 : .00084));
  const reduceSecondaryMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;

  function render() {
    if (stopped || !loaded || !intersecting || document.hidden) return;
    if (chamber) chamber.render(); else renderer.render(scene, camera);
    canvas.dataset.tac9Rotation = globe.rotation.y.toFixed(6);
    canvas.dataset.tac9Frames = String(++frames);
    canvas.dataset.tac9EnergyTime = (elapsed / 1000).toFixed(3);
    canvas.dataset.tac9CoronaRotation = corona.rotation.z.toFixed(6);
  }
  function resize() {
    if (stopped || !intersecting || document.hidden) return;
    const bounds = canvas.getBoundingClientRect();
    if (bounds.width < 1 || bounds.height < 1) return;
    renderer.setSize(Math.round(bounds.width), Math.round(bounds.height), false);
    camera.aspect = bounds.width / bounds.height;
    const angle = THREE.MathUtils.degToRad(camera.fov / 2);
    camera.position.set(0, 0, Math.max(1.15 / Math.sin(angle), 1.15 / (Math.sin(angle) * camera.aspect)) / .94);
    camera.lookAt(0, 0, 0);
    camera.updateProjectionMatrix();
    if (chamber) {
      chamber.resize(bounds.width,bounds.height);
      chamber.tick(elapsed / 1000);
    }
    render();
  }
  async function updateTexture(url) {
    chosenTexture = url;
    const revision = ++textureRevision;
    if (!faces.length) return;
    const texture = await getTexture(url);
    if (stopped || revision !== textureRevision) return;
    for (const material of faces) {
      material.map = texture;
      if ('emissiveMap' in material) material.emissiveMap = texture;
      material.needsUpdate = true;
    }
    render();
  }
  const observer = new ResizeObserver(resize);
  observer.observe(canvas);
  function setInView(visible) {
    if (stopped) return;
    const changed = visible !== intersecting;
    intersecting = visible;
    if (changed && visible) resize();
    if (loaded && visible) {
      instances.add(instance);
      if (changed) instance.resetClock();
    } else {
      instances.delete(instance);
    }
    if (!instances.size) cancelClock();
    else schedule();
  }
  const instance = {
    resetClock() { lastTime = nextFrame = 0; },
    due() {
      if (paused && !(chamber && window.TaC9VisualLightning?.cinematicAge >= 0)) return Infinity;
      if (!foreground && !chamber) return Infinity;
      return nextFrame;
    },
    tick(now) {
      if (!canvas.isConnected) { stop(); return; }
      if (!loaded || !intersecting || stopped) return;
      // Keep elapsed-time rotation. Drop missed frames instead of catching up.
      nextFrame = nextFrame && now < nextFrame + interval ? nextFrame + interval : now + interval;
      const delta = lastTime ? Math.min(100, now - lastTime) : 0;
      lastTime = now;
      elapsed += delta;
      // The requested main rotation is never disabled by Windows reduced-motion preferences.
      globe.rotation.y = manualRotation === null ? -elapsed * speed : manualRotation;
      globe.rotation.x = reduceSecondaryMotion ? -.035 : -.035 + Math.sin(elapsed * .0007) * .025;
      corona.rotation.z = -elapsed * .00034;
      if(chamber) {
        chamber.tick(elapsed / 1000);
        const age = window.TaC9VisualLightning?.cinematicAge ?? -1;
        if(age >= 0) globe.rotation.y *= 1 - THREE.MathUtils.smoothstep(age,0,1800);
      }
      const energy = canvas.id === 'bootEmblem3d' ? window.TaC9VisualLightning?.level || 0 : 0;
      const rimPulse = .5 + .5 * Math.sin(elapsed * .0017);
      blue.intensity = 1.65 + rimPulse * .26 + energy * 1.9;
      gold.intensity = .57 + (1 - rimPulse) * .13 + energy * .8;
      for (const material of energyMaterials) {
        material.uniforms.uTime.value = elapsed / 1000;
        material.uniforms.uBurst.value = energy;
      }
      render();
    }
  };
  function stop() {
    if (stopped) return;
    stopped = true;
    instances.delete(instance);
    observer.disconnect();
    for (const material of materials) material.dispose();
    environment.dispose();
    chamber?.dispose();
    renderer.dispose();
    if (!instances.size) cancelClock();
  }
  canvas.addEventListener('webglcontextlost', event => {
    event.preventDefault();
    loaded = false;
    setInView(intersecting);
    if (fallback) fallback.hidden = false;
  });
  canvas.addEventListener('webglcontextrestored', () => {
    if (stopped) return;
    loaded = true;
    setInView(intersecting);
    if (fallback) fallback.hidden = true;
    resize();
  });
  getModel().then(async gltf => {
    if (stopped) return;
    const model = gltf.scene.clone(true);
    const outerMeshes = [];
    model.updateMatrixWorld(true);
    model.traverse(object => {
      if (!object.isMesh) return;
      if (object.userData.tac9EnergyTier) {
        object.material = energyMaterial(object, options.compact || options.social);
        object.renderOrder = object.userData.tac9EnergyTier === 'core' ? 23 : object.userData.tac9EnergyTier === 'halo' ? 22 : 21;
        energyMaterials.push(object.material);
        if (object.userData.tac9EnergyOuter) outerMeshes.push(object);
      } else {
        object.material = object.material.clone();
        object.material.envMapIntensity = 0;
        if (object.material.name.includes('artwork') || object.material.name.includes('graphite shell')) {
          const previous = object.material;
          object.material = new THREE.MeshBasicMaterial({name:previous.name,map:previous.map,color:0xffffff});
          previous.dispose();
        }
      }
      materials.push(object.material);
      if (object.material.name.includes('curved artwork')) faces.push(object.material);
      if (object.material.map) object.material.map.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
    });
    for (const object of outerMeshes) {
      const transform = object.matrixWorld.clone();
      object.removeFromParent();
      transform.decompose(object.position, object.quaternion, object.scale);
      corona.add(object);
    }
    globe.add(model);
    if (chamber) await chamber.ready;
    await updateTexture(chosenTexture);
    if (stopped) return;
    if (chamber && (window.TaC9Splash.mode === 'fallback' || canvas.dataset.tac9Chamber === 'fallback')) {
      window.TaC9Splash.present('fallback');
      stop();
      return;
    }
    resize();
    loaded = true;
    setInView(intersecting);
    instance.tick(performance.now());
    canvas.dataset.tac9Visual = 'blender-globe';
    canvas.dataset.tac9EnergyMeshes = String(energyMaterials.length);
    canvas.dataset.tac9OuterMeshes = String(outerMeshes.length);
    canvas.dataset.tac9Surface = 'matte-no-glare';
    canvas.style.opacity = '1';
    if (fallback) fallback.hidden = true;
    if (chamber) window.TaC9Splash.present('ready');
  }).catch(error => {
    if (stopped) return;
    canvas.dataset.tac9Visual = 'still-fallback';
    if (chamber) window.TaC9Splash.present('fallback');
    if (fallback) fallback.hidden = false;
    console.error('TaC9 globe asset failed to load.', error);
  });

  return {
    setInView,
    beginIntro() { return chamber?.beginIntro(); },
    getRotation() { return globe.rotation.y; },
    setRotation(radians) { manualRotation = radians; globe.rotation.y = radians; render(); },
    resume() { manualRotation = null; },
    setTextureUrl(url) { if (url) updateTexture(url).catch(error => console.warn('TaC9 globe texture:', error)); },
    stop
  };
}
