// The opaque background movie and this transparent foreground share movie time.
// Delayed native startup can loop the early globe without advancing the pour.
export const GLASS_REVEAL_START = 7.20;
export const GLASS_CLEAR_TIME = 9.80;
const AIRBORNE = 5;
const RIVULET = 6;
const START = 5.88;
const clamp = value => Math.min(1, Math.max(0, value));
const ease = value => { const t = clamp(value); return t * t * (3 - 2 * t); };

// Contact point in the camera frame, diameter in picture heights, colour,
// silhouette, launch delay, travel time, cling time and which way the lip turns.
const hits = [
  [.262, .379, .43, 0, 0, .00, .49, .80, -1],
  [.717, .319, .39, 1, 1, .04, .55, .94, 1],
  [.453, .722, .40, 0, 2, .13, .57, .88, 1],
  [.818, .691, .36, 1, 4, .15, .57, .76, -1],
  [.562, .159, .35, 0, 3, .18, .61, 1.03, -1],
  [.384, .252, .22, 1, 3, .22, .59, .82, -1],
  [.155, .724, .29, 1, 2, .26, .62, .96, 1],
  [.625, .549, .29, 0, 1, .36, .56, .89, -1],
  [.887, .391, .15, 0, 4, .34, .65, .73, 1],
  [.341, .864, .16, 1, 0, .40, .63, .73, -1],
  [.520, .377, .12, 1, 4, .46, .55, .68, 1],
  [.087, .297, .13, 0, 1, .48, .67, .82, -1],
];

function sprite(ctx, image, column, color, x, y, width, height, rotation = 0, flip = 1) {
  const TILE=image.naturalHeight/2;
  ctx.save();
  ctx.translate(x, y);
  ctx.rotate(rotation);
  ctx.scale(flip, 1);
  ctx.drawImage(image, column * TILE, color * TILE, TILE, TILE,
    -width / 2, -height / 2, width, height);
  ctx.restore();
}

function slidingFilm(ctx, image, column, color, x, y, diameter, flip, strain, drift) {
  const TILE=image.naturalHeight/2;
  // Move a continuous texture down the glass. Its top stays attached while the
  // lower reservoir sags. Local stretch thins the liquid and bends its neck.
  // Adjacent source strips meet at exactly the same deformed boundary.
  const bands = Math.max(28,Math.min(224,Math.ceil(diameter*(1+strain)/2.6)));
  const bend = u => strain * diameter * u ** 1.6;
  ctx.save();
  for (let band = 0; band < bands; band++) {
    const v0 = band / bands, v1 = (band + 1) / bands;
    const v = (v0 + v1) / 2;
    const y0 = Math.round(y + (v0 - .5) * diameter + bend(v0));
    const y1 = Math.round(y + (v1 - .5) * diameter + bend(v1));
    if (y1 <= y0) continue;
    const width = diameter / (1 + strain * (.25 + .61 * (1 - v)));
    const center = drift * diameter * strain * v * v;
    ctx.setTransform(flip,0,0,1,x+center,y0);
    ctx.drawImage(image, column * TILE, (color + v0) * TILE, TILE, TILE / bands,
      -width / 2, 0, width, y1-y0);
  }
  ctx.restore();
}

function makeNecks(atlas) {
  const TILE=atlas.naturalHeight/2;
  return [0,1].map(color => {
    const mask = document.createElement('canvas');
    mask.width = mask.height = TILE;
    const context = mask.getContext('2d');
    context.drawImage(atlas,RIVULET*TILE,color*TILE,TILE,TILE,0,0,TILE,TILE);
    // Fade the thick end into the translucent reservoir to prevent a second
    // squared-off contact edge from showing through its thin center.
    const fade = context.createLinearGradient(0,0,0,TILE);
    fade.addColorStop(0,'transparent');
    fade.addColorStop(.095,'#fff');
    fade.addColorStop(.57,'#fff');
    fade.addColorStop(.91,'transparent');
    context.globalCompositeOperation = 'destination-in';
    context.fillStyle = fade;
    context.fillRect(0,0,TILE,TILE);
    return mask;
  });
}

function trailingHoney(ctx, neck, contactX, contactY, x, y, diameter, strain, sliding, flip) {
  // The contact line sticks to the glass until tension peels it free. The
  // moving reservoir below it draws a narrow, optically shaded neck. Render
  // this first so its thick end joins the body without an overlapping seam.
  const pinnedY = contactY - diameter * .18;
  const bottom = y + diameter * strain * .29;
  const peeled = ease((sliding - .27) / .67) ** 2;
  const top = pinnedY + (bottom - pinnedY) * peeled;
  const length = bottom - top;
  if (length < diameter * .29) return;
  const tension = clamp((length / diameter - .29) / .40);
  const width = diameter * (.40 - tension * .20) * (1 - .64 * peeled);
  const topX = contactX + (x - contactX) * peeled;
  ctx.save();
  ctx.globalAlpha = .62 * tension * (1 - peeled);
  ctx.transform(1, 0, (x - topX) / length, 1, topX, top);
  ctx.scale(flip, 1);
  ctx.drawImage(neck,-width / 2, -.065 * length, width, length * 1.13);
  ctx.restore();
}

export function createGlassHoney(canvas) {
  const image = new Image();
  const scale=window.devicePixelRatio||1;
  const uhd=innerWidth*scale>2560 || innerHeight*scale>1440;
  const standard=new URL('./assets/glass-honey-atlas.png',import.meta.url).href;
  image.src=uhd?new URL('./assets/glass-honey-atlas-2160.png',import.meta.url).href:standard;
  let ctx = null, necks = null, loaded = false, dirty = false, disposed = false;
  const ready = image.decode().catch(error=>{
    if(!uhd)throw error;
    image.src=standard;
    return image.decode();
  }).then(() => { loaded = true; });

  function clear() {
    if (dirty && ctx) ctx.clearRect(0, 0, canvas.width, canvas.height);
    dirty = false;
  }

  function draw(seconds) {
    if (disposed || !loaded || !Number.isFinite(seconds) || seconds < START || seconds >= GLASS_CLEAR_TIME) {
      clear();
      return 0;
    }
    if (!ctx) {
      ctx = canvas.getContext('2d', { alpha: true });
      if (!ctx) return 0;
    }
    const cssWidth = canvas.clientWidth, cssHeight = canvas.clientHeight;
    if (!cssWidth || !cssHeight) return 0;
    // Limit backing memory on high-DPI / 4K desktops. The atlas and render
    // stay sharp at 1440p while leaving room for the app during startup.
    const ratio = Math.min(window.devicePixelRatio || 1, 3, Math.sqrt((uhd?8294400:3686400) / (cssWidth * cssHeight)));
    const width = Math.round(cssWidth * ratio), height = Math.round(cssHeight * ratio);
    if (canvas.width !== width || canvas.height !== height) {
      canvas.width = width;
      canvas.height = height;
    } else clear();
    dirty = true;

    const fit = cssWidth / cssHeight <= .8 ? Math.min : Math.max;
    const pictureHeight = fit(height, width * 9 / 16);
    const pictureWidth = pictureHeight * 16 / 9;
    const centerX = width / 2, centerY = height / 2;
    let visible = 0;

    for (const [u, v, scale, color, shape, delay, flight, hold, flip] of hits) {
      const elapsed = seconds - START - delay;
      if (elapsed < 0) continue;
      const travel = clamp(elapsed / flight);
      const touch = elapsed - flight;
      const dx = (u - .5) * pictureWidth, dy = (v - .5) * pictureHeight;
      const contactX = centerX + dx, contactY = centerY + dy;
      const ballSize = scale * pictureHeight;
      const theta = Math.atan2(dy, dx);
      if (touch < .095) {
        const projection = travel / (3.4 - 2.4 * travel);
        const p = .093 + .907 * projection;
        const x = centerX + dx * p + Math.sin(travel * Math.PI) * dy * .10;
        const y = centerY + dy * p - Math.sin(travel * Math.PI) * pictureHeight * .047;
        const size = ballSize * (.13 + .50 * projection);
        const squeeze = ease(touch / .085);
        ctx.globalAlpha = 1 - ease(touch / .095);
        sprite(ctx, image, AIRBORNE, color, x, y, size * (1.08 - squeeze * .14), size * (.52 + squeeze * .56), theta + Math.PI);
        ctx.globalAlpha = 1;
      }
      if (touch < 0) {
        visible++;
        continue;
      }
      const expand = ease(touch / .139);
      const recoil = touch > .139 ? .09 * Math.exp(-13 * (touch - .139)) * Math.sin(25 * (touch - .139)) : 0;
      const diameter = ballSize * (.42 + .58 * expand + recoil);
      const release = START + delay + flight + hold;
      const leave = GLASS_CLEAR_TIME - .045 - .24 * (1 - v) - .10 * delay;
      const sliding = clamp((seconds - release) / (leave - release));
      const creep = .038 * pictureHeight * ease((touch - .21) / (hold + .27));
      const y = contactY + creep + (height - contactY + diameter * .70) * (sliding ** 2.18);
      const x = contactX + .023 * pictureHeight * flip * sliding ** 1.6;
      const strain = .14 * ease((touch - .16) / .57) + .95 * Math.sin(Math.PI * sliding) ** 1.35 - .14 * sliding;
      if (scale > .20 && sliding > 0) {
        necks ??= makeNecks(image);
        trailingHoney(ctx, necks[color], contactX, contactY, x, y, diameter, strain, sliding, flip);
      }
      if (y - diameter * .52 > height || x + diameter * .60 < 0 || x - diameter * .60 > width) continue;
      ctx.globalAlpha = ease(touch / .071);
      if (strain < .014) sprite(ctx, image, shape, color, x, y, diameter, diameter, 0, flip);
      else slidingFilm(ctx, image, shape, color, x, y, diameter, flip, strain, flip * .14);
      ctx.globalAlpha = 1;
      visible++;
    }
    return visible;
  }

  function dispose() {
    disposed = true;
    clear();
    necks = null;
    canvas.width = canvas.height = 1;
  }

  return { ready, draw, dispose };
}
