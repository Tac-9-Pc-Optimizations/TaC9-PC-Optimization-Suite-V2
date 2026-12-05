(function (global) {
  'use strict';
  const assetRoot = new URL('./assets/splash-lightning/', document.currentScript.src);
  const clamp = value => Math.max(0, Math.min(1, value));
  const smooth = value => { const t = clamp(value); return t * t * (3 - 2 * t); };
  const smoother = value => { const t = clamp(value); return t * t * t * (t * (t * 6 - 15) + 10); };
  const transitionMs = 4600;
  const transitionScale = transitionMs / 6200;
  const zones = [
    [1.03, .06, .78, .34, 'blue'], [.91, -.03, .69, .25, 'blue'],
    [-.03, .73, .25, .55, 'blue'], [.02, .42, .30, .49, 'gold'],
    [1.03, .65, .78, .53, 'gold'], [.08, -.03, .27, .25, 'gold'],
    [1.03, .88, .75, .69, 'blue'], [-.03, .93, .23, .72, 'gold'],
    [.58, -.04, .52, .18, 'blue']
  ];
  let assets;
  function loadAssets() {
    if (assets) return assets;
    const names = ['emblem-discharge.png'];
    for (const color of ['blue', 'gold']) for (let i = 0; i < 4; i++) names.push(`${color}-${i}.png`);
    assets = Promise.all(names.map(async name => {
      const image = new Image();
      image.src = new URL(`${name}?visual=r3-final`, assetRoot).href;
      await image.decode();
      return [name, image];
    })).then(entries => Object.fromEntries(entries));
    return assets;
  }

  function mount(canvas, emblem) {
    const context = canvas.getContext('2d', { alpha: true });
    let width = 0, height = 0, ratio = 1, frame = 0, lastFrame = 0;
    let stopped = false, images = null, nextCluster = 0, cluster = 0, strikes = [], burst = null;
    let source = { x: 0, y: 0, radius: 100 };
    const ready = loadAssets().then(result => {
      images = result;
      canvas.dataset.tac9Lightning = 'blender-rendered';
      canvas.dataset.tac9LightningPlates = '9';
    }).catch(error => console.error('TaC9 Blender splash plates did not load.', error));

    function resize() {
      width = innerWidth;
      height = innerHeight;
      ratio = Math.min(devicePixelRatio || 1, 2);
      canvas.width = Math.round(width * ratio);
      canvas.height = Math.round(height * ratio);
      context.setTransform(ratio, 0, 0, ratio, 0, 0);
      context.imageSmoothingEnabled = true;
      context.imageSmoothingQuality = 'high';
      const box = emblem.getBoundingClientRect();
      source = { x: box.x + box.width / 2, y: box.y + box.height / 2, radius: Math.min(box.width, box.height) * .43 };
      if (emblem.dataset.tac9EmblemCenter) {
        const center = emblem.dataset.tac9EmblemCenter.split(',').map(Number);
        source = { x:center[0], y:center[1], radius:Math.min(width,height)*.19 };
      }
      canvas.dataset.tac9Origin = `${source.x.toFixed(1)},${source.y.toFixed(1)}`;
      if (!burst) { strikes = []; nextCluster = 0; }
    }

    function createStrike(start, end, color, variant, born, power = 1, doubleStrike = false) {
      return { start, end, color, variant: variant % 4, born, duration: 1250 * (burst ? transitionScale : 1), power, doubleStrike, returned: false };
    }
    function edgeStrike(index, born) {
      const zone = zones[index % zones.length];
      const shift = Math.sin(index * 1.71) * .017;
      return createStrike({ x: (zone[0] + shift) * width, y: zone[1] * height },
        { x: zone[2] * width, y: (zone[3] - shift) * height }, zone[4], index, born);
    }
    function envelope(age, doubleStrike) {
      const leader = smooth(age / 48);
      const main = Math.exp(-Math.max(0, age - 160) / 260);
      const returnStroke = doubleStrike ? .94 * Math.exp(-Math.pow((age - 365) / 66, 2)) : 0;
      return clamp(leader * main + returnStroke);
    }
    function drawStrike(strike, now) {
      const age = (now - strike.born) / (burst ? transitionScale : 1);
      if (age < 0) return 0;
      const tail = burst ? 1 - smoother(((now - burst.started) / transitionScale - 5000) / 1200) : 1;
      const power = clamp(envelope(age, strike.doubleStrike) * strike.power) * tail;
      if (strike.doubleStrike && age >= 330 && !strike.returned) {
        strike.returned = true;
        canvas.dataset.tac9DoubleStrikes = String(Number(canvas.dataset.tac9DoubleStrikes || 0) + 1);
      }
      if (power < .006) return 0;
      const image = images[`${strike.color}-${strike.variant}.png`];
      const dx = strike.end.x - strike.start.x, dy = strike.end.y - strike.start.y;
      const length = Math.hypot(dx, dy);
      // Plate anchors come from the Blender orthographic camera's actual framing.
      const plateWidth = length / .807692308;
      const plateHeight = plateWidth * image.height / image.width;
      context.save();
      context.translate(strike.start.x, strike.start.y);
      context.rotate(Math.atan2(dy, dx));
      context.globalCompositeOperation = 'screen';
      context.globalAlpha = power;
      context.drawImage(image, -plateWidth * .096153846, -plateHeight / 2, plateWidth, plateHeight);
      context.restore();
      return power;
    }
    function drawDischarge(size, opacity) {
      context.save();
      context.globalCompositeOperation = 'screen';
      context.globalAlpha = clamp(opacity);
      context.drawImage(images['emblem-discharge.png'], source.x - size / 2, source.y - size / 2, size, size);
      context.restore();
    }
    function drawBurst(now) {
      const elapsed = now - burst.started;
      const age = elapsed / transitionScale;
      global.TaC9VisualLightning.cinematicAge = age;
      const charge = smooth(age / 850);
      const expansion = clamp((age - 1550) / 4650);
      const reach = Math.hypot(Math.max(source.x, width - source.x), Math.max(source.y, height - source.y));
      const light = age < 850 ? charge * .76 : clamp(Math.exp(-(age - 850) / 880) + .42 * Math.exp(-Math.pow((age - 2100) / 440, 2)));
      global.TaC9VisualLightning.level = Math.max(global.TaC9VisualLightning.level, light);
      if (age > 1400) drawDischarge(source.radius * (2.2 + charge * 1.2) + smooth(expansion) * reach * .85, light * .5);
      if (expansion > 0) {
        document.body.dataset.tac9Reveal = 'expanding';
        const feather = Math.max(90, reach * .24);
        const radius = smoother(expansion) * (reach + feather + 2);
        canvas.dataset.tac9RevealRadius = radius.toFixed(2);
        burst.app.style.maskImage = `radial-gradient(circle at ${source.x}px ${source.y}px,#000 ${Math.max(0, radius - feather)}px,transparent ${Math.max(1, radius)}px)`;
      }
      if (elapsed >= transitionMs) {
        const done = burst;
        done.app.style.maskImage = done.maskImage;
        document.body.classList.add('tac9-revealed');
        done.app.classList.remove('tac9-burst-reveal');
        document.body.dataset.tac9Reveal = 'complete';
        document.body.dataset.tac9RevealDuration = String(Math.round(elapsed));
        canvas.dataset.tac9Reveal = 'complete';
        stop();
        canvas.remove();
        done.resolve();
      }
    }
    function render(now) {
      if (stopped) return;
      frame = requestAnimationFrame(render);
      if (!images || document.hidden || now - lastFrame < 1000 / 60 - .75) return;
      lastFrame = now;
      context.clearRect(0, 0, width, height);
      if (!burst && !emblem.classList.contains('tac9-chamber-canvas') && now >= nextCluster) {
        for (let i = 0; i < 4; i++) {
          const strike = edgeStrike(cluster * 3 + i * 2, now + i * 85);
          strike.doubleStrike = cluster % 3 === 1 && i === 1;
          strikes.push(strike);
        }
        cluster++;
        nextCluster = now + 780 + Math.sin(cluster * 1.7) * 95;
      }
      strikes = strikes.filter(item => now - item.born < item.duration);
      let energy = 0;
      for (const strike of strikes) energy = Math.max(energy, drawStrike(strike, now));
      global.TaC9VisualLightning.level = energy * .80;
      if (!burst) global.TaC9VisualLightning.level = .25;
      canvas.dataset.tac9LightningFrames = String(Number(canvas.dataset.tac9LightningFrames || 0) + 1);
      if (burst) drawBurst(now);
    }
    function stop() {
      stopped = true;
      cancelAnimationFrame(frame);
      global.removeEventListener('resize', resize);
      global.TaC9VisualLightning.level = 0;
    }
    resize();
    global.addEventListener('resize', resize, { passive: true });
    frame = requestAnimationFrame(render);
    return {
      stop, freeze: stop, finalStorm() {},
      async revealSuite(app) {
        await ready;
        if (burst) return burst.promise;
        if (!images || stopped) {
          document.body.classList.remove('booting');
          document.body.classList.add('tac9-revealed');
          document.body.dataset.tac9Reveal = 'complete';
          stop();
          canvas.remove();
          return;
        }
        resize();
        canvas.style.position = 'fixed';
        canvas.style.inset = '0';
        canvas.style.zIndex = '1100';
        document.body.append(canvas);
        const promise = new Promise(resolve => {
          burst = { started: performance.now(), app, maskImage: app.style.maskImage, resolve };
        });
        burst.promise = promise;
        app.style.maskImage = `radial-gradient(circle at ${source.x}px ${source.y}px,#000 0px,transparent 1px)`;
        app.classList.add('tac9-burst-reveal');
        document.body.classList.remove('booting');
        document.body.dataset.tac9Reveal = 'charging';
        canvas.dataset.tac9TransitionMs = String(transitionMs);
        // Three asymmetric waves share the same timeline as the camera and feathered reveal.
        for (const [wave, delay] of [1520, 2920, 4180].entries()) {
          for (let i = 0; i < (wave === 2 ? 5 : 7); i++) {
            const zone = zones[(i * 2 + wave + 1) % zones.length];
            const end = { x: zone[0] * width, y: zone[1] * height };
            const angle = Math.atan2(end.y - source.y, end.x - source.x);
            const start = { x: source.x + Math.cos(angle) * source.radius * .62, y: source.y + Math.sin(angle) * source.radius * .62 };
            strikes.push(createStrike(start, end, i % 2 ? 'blue' : 'gold', i + wave, burst.started + (delay + i * 70) * transitionScale, 1, wave === 1 && i === 2));
          }
        }
        return promise;
      }
    };
  }
  global.TaC9VisualLightning = { mount, level: 0, cinematicAge: -1 };
})(window);
