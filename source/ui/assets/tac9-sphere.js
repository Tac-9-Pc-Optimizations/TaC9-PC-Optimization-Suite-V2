import * as THREE from './vendor/three.module.min.js';

const DEFAULT_TEXTURE = '/projects/TaC9-X3D-Core-Tester/assets/TaC9_Emblem.png';
const DEFAULT_BACKGROUND_TEXTURE = './assets/TaC9_Emblem_Background.png';

function createCurvedFaceGeometry(radius = 0.92, rings = 24, segments = 128, sphereRadius = 1.0) {
  const positions = [0, 0, sphereRadius + 0.008];
  const normals = [0, 0, 1];
  const uvs = [0.5, 0.5];
  const indices = [];

  for (let ring = 1; ring <= rings; ring += 1) {
    const radial = radius * ring / rings;
    const z = Math.sqrt(Math.max(0, sphereRadius * sphereRadius - radial * radial)) + 0.008;
    for (let segment = 0; segment < segments; segment += 1) {
      const angle = Math.PI * 2 * segment / segments;
      const x = Math.cos(angle) * radial;
      const y = Math.sin(angle) * radial;
      positions.push(x, y, z);
      const normal = new THREE.Vector3(x, y, z).normalize();
      normals.push(normal.x, normal.y, normal.z);
      uvs.push(0.5 + x / (radius * 2), 0.5 + y / (radius * 2));
    }
  }

  for (let segment = 0; segment < segments; segment += 1) {
    indices.push(0, 1 + segment, 1 + ((segment + 1) % segments));
  }

  for (let ring = 1; ring < rings; ring += 1) {
    const innerStart = 1 + (ring - 1) * segments;
    const outerStart = 1 + ring * segments;
    for (let segment = 0; segment < segments; segment += 1) {
      const next = (segment + 1) % segments;
      const a = innerStart + segment;
      const b = outerStart + segment;
      const c = outerStart + next;
      const d = innerStart + next;
      indices.push(a, b, c, a, c, d);
    }
  }

  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geometry.setAttribute('normal', new THREE.Float32BufferAttribute(normals, 3));
  geometry.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  geometry.setIndex(indices);
  geometry.computeBoundingSphere();
  return geometry;
}

function configureTexture(texture, renderer, options = {}) {
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = Math.min(renderer.capabilities.getMaxAnisotropy(), options.social ? 4 : 16);
  texture.minFilter = THREE.LinearMipmapLinearFilter;
  texture.magFilter = THREE.LinearFilter;
  texture.generateMipmaps = true;
  texture.needsUpdate = true;
  return texture;
}

const LIGHTNING_SLOTS = [
  { start: 1.78, end: 2.94 },
  { start: -1.34, end: -0.18 },
  { start: 3.10, end: 4.24 },
  { start: 0.10, end: 1.24 }
];

function createLightningTexture(side, index, compact, social) {
  const size = social ? 256 : (compact ? 320 : 512);
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const context = canvas.getContext('2d', { alpha: true });
  const slot = LIGHTNING_SLOTS[index % LIGHTNING_SLOTS.length];
  const angleShift = (Math.random() - 0.5) * 0.22;
  const center = size * 0.5;
  const baseRadius = size * (social ? 0.462 : 0.468);
  const segmentCount = social ? 7 : (compact ? 9 : 11);
  const points = [];

  const pointAt = (angle, radius) => ({
    x: center + Math.cos(angle) * radius,
    y: center - Math.sin(angle) * radius
  });

  for (let segment = 0; segment <= segmentCount; segment += 1) {
    const progress = segment / segmentCount;
    const angle = slot.start + angleShift + (slot.end - slot.start) * progress;
    const endpoint = segment === 0 || segment === segmentCount;
    const jag = endpoint ? 0 : (Math.random() - 0.5) * size * (social ? 0.045 : 0.055);
    const rhythm = Math.sin(progress * Math.PI * 3 + index * 1.7) * size * 0.012;
    points.push(pointAt(angle, baseRadius + jag + rhythm));
  }

  const paths = [points];
  const branchCount = social ? 1 : (compact ? 2 : 3);
  for (let branchIndex = 0; branchIndex < branchCount; branchIndex += 1) {
    const progress = (branchIndex + 1) / (branchCount + 1);
    const pointIndex = Math.max(1, Math.min(points.length - 2, Math.round(progress * segmentCount)));
    const origin = points[pointIndex];
    const originAngle = slot.start + angleShift + (slot.end - slot.start) * pointIndex / segmentCount;
    const direction = (branchIndex + index) % 2 === 0 ? -1 : 1;
    const branch = [origin];
    const branchSegments = social ? 2 : 3;
    for (let segment = 1; segment <= branchSegments; segment += 1) {
      const branchProgress = segment / branchSegments;
      const angle = originAngle + direction * branchProgress * (social ? 0.18 : 0.23);
      const radialDirection = branchIndex % 2 === 0 ? -1 : 1;
      const radius = baseRadius + radialDirection * branchProgress * size * (social ? 0.012 : 0.016) + (Math.random() - 0.5) * size * 0.009;
      branch.push(pointAt(angle, radius));
    }
    paths.push(branch);
  }

  const color = side < 0 ? '255, 205, 25' : '27, 147, 255';
  const drawPaths = (lineWidth, alpha, blur, strokeStyle) => {
    context.lineCap = 'round';
    context.lineJoin = 'round';
    context.lineWidth = lineWidth;
    context.globalAlpha = alpha;
    context.strokeStyle = strokeStyle;
    context.shadowColor = `rgb(${color})`;
    context.shadowBlur = blur;
    paths.forEach((path, pathIndex) => {
      context.beginPath();
      context.moveTo(path[0].x, path[0].y);
      for (let pointIndex = 1; pointIndex < path.length; pointIndex += 1) {
        context.lineTo(path[pointIndex].x, path[pointIndex].y);
      }
      if (pathIndex > 0) context.globalAlpha = alpha * 0.72;
      context.stroke();
      context.globalAlpha = alpha;
    });
  };

  context.save();
  context.globalCompositeOperation = 'screen';
  drawPaths(size * (social ? 0.055 : 0.06), 0.19, size * 0.07, `rgb(${color})`);
  drawPaths(size * (social ? 0.018 : 0.02), 0.78, size * 0.035, `rgb(${color})`);
  drawPaths(Math.max(1.2, size * 0.006), 1, size * 0.012, side < 0 ? '#fff6bd' : '#e4f6ff');
  context.restore();

  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.minFilter = THREE.LinearFilter;
  texture.magFilter = THREE.LinearFilter;
  texture.generateMipmaps = false;
  texture.needsUpdate = true;
  return texture;
}

function createLightningLayer(options) {
  const compact = options.compact === true;
  const social = options.social === true;
  const count = social ? 2 : (compact ? 3 : 4);
  const group = new THREE.Group();
  const bolts = [];
  for (let index = 0; index < count; index += 1) {
    const side = index % 2 === 0 ? -1 : 1;
    const texture = createLightningTexture(side, index, compact, social);
    const material = new THREE.MeshBasicMaterial({
      map: texture,
      transparent: true,
      opacity: social ? 0.24 : 0.18,
      blending: THREE.AdditiveBlending,
      depthTest: false,
      depthWrite: false,
      side: THREE.DoubleSide,
      toneMapped: false
    });
    const plane = new THREE.Mesh(new THREE.PlaneGeometry(2.08, 2.08), material);
    plane.position.z = 0.02 + index * 0.002;
    plane.renderOrder = 40 + index;
    group.add(plane);
    bolts.push({
      side,
      index,
      plane,
      flashStartedAt: -1000,
      flashDuration: 270,
      nextShapeAt: index * (social ? 150 : 110)
    });
  }
  return { group, bolts, compact, social };
}

function updateLightningLayer(layer, elapsed) {
  layer.bolts.forEach(bolt => {
    if (elapsed >= bolt.nextShapeAt) {
      const nextTexture = createLightningTexture(bolt.side, bolt.index, layer.compact, layer.social);
      const previousTexture = bolt.plane.material.map;
      bolt.plane.material.map = nextTexture;
      bolt.plane.material.needsUpdate = true;
      if (previousTexture) previousTexture.dispose();
      bolt.flashStartedAt = elapsed;
      bolt.flashDuration = (layer.social ? 260 : 280) + Math.random() * (layer.social ? 110 : 150);
      bolt.nextShapeAt = elapsed + 430 + Math.random() * (layer.social ? 220 : 270);
    }
    const age = (elapsed - bolt.flashStartedAt) / bolt.flashDuration;
    let flash = 0;
    if (age >= 0 && age < 0.12) flash = age / 0.12;
    else if (age < 0.25) flash = 1 - (age - 0.12) / 0.13 * 0.82;
    else if (age < 0.39) flash = 0.18 + (age - 0.25) / 0.14 * 0.66;
    else if (age < 1) flash = 0.84 * (1 - (age - 0.39) / 0.61);
    bolt.plane.material.opacity = (layer.social ? 0.24 : 0.18) + flash * (layer.social ? 0.76 : 0.82);
  });
}

function buildSphereModel(renderer, textureUrl, options, onTextureReady) {
  const model = new THREE.Group();
  const lightweight = options.social === true;
  const compact = options.compact === true;
  const sphereSegments = lightweight ? 48 : (compact ? 80 : 112);
  const sphereRings = lightweight ? 32 : (compact ? 56 : 80);
  const faceSegments = lightweight ? 64 : (compact ? 96 : 128);
  const faceRings = lightweight ? 14 : (compact ? 19 : 24);
  const textureLoader = new THREE.TextureLoader();
  const texture = textureLoader.load(
    textureUrl,
    loaded => {
      configureTexture(loaded, renderer, options);
      if (onTextureReady) onTextureReady();
    }
  );

  const shellTexture = textureLoader.load(
    options.backgroundTextureUrl || DEFAULT_BACKGROUND_TEXTURE,
    loaded => {
      configureTexture(loaded, renderer, options);
      loaded.wrapS = THREE.RepeatWrapping;
      loaded.repeat.set(2, 1);
      loaded.offset.x = 0.25;
      loaded.needsUpdate = true;
    }
  );

  const shell = new THREE.Mesh(
    new THREE.SphereGeometry(1, sphereSegments, sphereRings),
    new THREE.MeshBasicMaterial({ map: shellTexture, color: 0xffffff, toneMapped: false })
  );
  model.add(shell);

  const faceGeometry = createCurvedFaceGeometry(0.92, faceRings, faceSegments);
  const faceMaterial = new THREE.MeshBasicMaterial({
    map: texture,
    transparent: true,
    alphaTest: 0.015,
    side: THREE.FrontSide,
    toneMapped: false
  });

  const front = new THREE.Mesh(faceGeometry, faceMaterial);
  model.add(front);

  const backMaterial = faceMaterial.clone();
  const back = new THREE.Mesh(faceGeometry, backMaterial);
  back.rotation.y = Math.PI;
  model.add(back);

  return { model, texture, shellTexture, faceMaterials: [faceMaterial, backMaterial] };
}

export function mountTaC9Sphere(canvas, options = {}) {
  if (!canvas) return null;

  const fallback = canvas.parentElement && canvas.parentElement.querySelector('.sphere-fallback');
  canvas.style.opacity = '0';
  canvas.style.transition = 'opacity 140ms ease-out';

  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: 'high-performance' });
  } catch (_) {
    return null;
  }

  renderer.setClearColor(0x000000, 0);
  renderer.setPixelRatio(options.social ? Math.min(1.55, window.devicePixelRatio || 1) : Math.min(3, (window.devicePixelRatio || 1) * 1.35));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = options.compact ? 1.58 : 1.38;

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(options.compact ? 31 : 33, 1, 0.1, 100);
  camera.position.set(0, 0, options.compact ? 3.55 : 3.42);

  let stopped = false;
  const revealTexture = () => {
    if (stopped) return;
    canvas.style.opacity = '1';
    if (fallback) fallback.hidden = true;
  };
  const { model, texture, shellTexture, faceMaterials } = buildSphereModel(renderer, options.textureUrl || DEFAULT_TEXTURE, options, revealTexture);
  let activeTexture = texture;
  model.rotation.x = -0.08;
  scene.add(model);
  const lightning = createLightningLayer(options);
  scene.add(lightning.group);

  let frame = 0;
  let lastRenderedAt = 0;
  let manualRotation = null;
  const start = performance.now();
  const speed = Math.abs(options.speed || (options.compact ? 0.00056 : 0.00084));
  const frameInterval = 1000 / (options.maxFps || (options.social ? 30 : 60));

  function resize() {
    const rect = canvas.getBoundingClientRect();
    const width = Math.max(1, Math.round(rect.width));
    const height = Math.max(1, Math.round(rect.height));
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
  }

  function render(now) {
    if (stopped || !canvas.isConnected) return;
    frame = requestAnimationFrame(render);
    if (canvas.getClientRects().length === 0) return;
    if ((now - lastRenderedAt) < frameInterval) return;
    lastRenderedAt = now;
    const elapsed = now - start;
    model.rotation.y = manualRotation === null ? -elapsed * speed : manualRotation;
    model.rotation.x = -0.075 + Math.sin(elapsed * 0.00105) * 0.055;
    model.rotation.z = Math.sin(elapsed * 0.00073) * 0.026;
    model.position.y = Math.sin(elapsed * 0.00135) * (options.compact ? 0.018 : 0.026);
    lightning.group.position.y = model.position.y;
    updateLightningLayer(lightning, elapsed);
    renderer.render(scene, camera);
  }

  resize();
  const observer = new ResizeObserver(resize);
  observer.observe(canvas);
  frame = requestAnimationFrame(render);

  return {
    getRotation() { return model.rotation.y; },
    setRotation(radians) { manualRotation = radians; },
    resume() { manualRotation = null; },
    setTextureUrl(url) {
      if (!url) return;
      new THREE.TextureLoader().load(url, loaded => {
        if (stopped) {
          loaded.dispose();
          return;
        }
        configureTexture(loaded, renderer, options);
        faceMaterials.forEach(material => {
          material.map = loaded;
          material.needsUpdate = true;
        });
        const previous = activeTexture;
        activeTexture = loaded;
        if (previous && previous !== loaded) previous.dispose();
        revealTexture();
      });
    },
    stop() {
      stopped = true;
      cancelAnimationFrame(frame);
      observer.disconnect();
      if (activeTexture) activeTexture.dispose();
      if (shellTexture) shellTexture.dispose();
      lightning.bolts.forEach(bolt => {
        bolt.plane.geometry.dispose();
        if (bolt.plane.material.map) bolt.plane.material.map.dispose();
        bolt.plane.material.dispose();
      });
      renderer.dispose();
    }
  };
}
