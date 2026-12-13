// These two animated regions use coordinates in the original photograph. The
// same crop and camera move apply to the plate, its window frames and the fire.
export function addRoomWeather(room, photo) {
  const tau = 2 * Math.PI;
  const clamp = value => Math.min(1, Math.max(0, value));
  const reference = {width:1672,height:941};
  const photoScaleX = photo.naturalWidth / reference.width;
  const photoScaleY = photo.naturalHeight / reference.height;
  const rasterScale = Math.min(2,photoScaleX,photoScaleY);
  function region(x, y, width, height) {
    const layer = document.createElement('canvas');
    layer.width = Math.round(width*rasterScale);
    layer.height = Math.round(height*rasterScale);
    layer.style.cssText = 'position:absolute;pointer-events:none;';
    layer.style.left = (100 * x / reference.width) + '%';
    layer.style.top = (100 * y / reference.height) + '%';
    layer.style.width = (100 * width / reference.width) + '%';
    layer.style.height = (100 * height / reference.height) + '%';
    room.append(layer);
    const ctx = layer.getContext('2d', {willReadFrequently:true});
    const source = document.createElement('canvas');
    source.width = layer.width;
    source.height = layer.height;
    const sc = source.getContext('2d', {willReadFrequently:true});
    sc.drawImage(photo, x*photoScaleX, y*photoScaleY, width*photoScaleX, height*photoScaleY, 0, 0, source.width, source.height);
    return {ctx, source, width, height, sx:source.width/width, sy:source.height/height,
      pixels:sc.getImageData(0, 0, source.width, source.height)};
  }
  function mask(region, weight) {
    const canvas = document.createElement('canvas');
    canvas.width = region.source.width;
    canvas.height = region.source.height;
    const ctx = canvas.getContext('2d');
    const data = ctx.createImageData(canvas.width, canvas.height);
    for (let y = 0; y < canvas.height; y++) {
      for (let x = 0; x < canvas.width; x++) {
        const i = 4 * (y * canvas.width + x);
        const p = region.pixels.data;
        data.data[i + 3] = 255 * clamp(weight(x/region.sx, y/region.sy, p[i], p[i+1], p[i+2]));
      }
    }
    ctx.putImageData(data, 0, 0);
    return canvas;
  }
  const pane = region(1335, 0, 337, 510);
  // Blue light transmits through these panes. The warm walnut mullions and
  // the nearby spruce occlude the falling snow.
  const glass = mask(pane, (x,y,r,g,b) => {
    const px=x+1335;
    // The case has a sloping roof in this shot. Only paint through the
    // window above it; the monitor and GPU glass are both indoors.
    const limit=px<1360 ? 320 : px<1545 ? 284-(px-1360)*.28 : 230+(px-1545)*.11;
    return clamp((limit-y)/3)*clamp((b-r-5)/18)*clamp((b-g+1)/13);
  });
  const flakes = Array.from({length:126}, (_, i) => {
    const variation = n => { const v = Math.sin((i+1)*n)*43758.5453; return v - Math.floor(v); };
    return {x:variation(41.32), y:variation(71.45), size:.65+1.65*variation(19.57),
      drift:variation(83.5), near:i%3===0, alpha:.22+.57*variation(32.9)};
  });
  const hearth = region(0, 349, 137, 194);
  const flames = mask(hearth, (x,y,r,g,b) => clamp((r-96)/65) * clamp((r-b-15)/52) *
    clamp((y-5)/20) * clamp((187-y)/24) * clamp((134-x)/12));
  function drawSnow(cycle) {
    const ctx = pane.ctx, w = pane.width, h = pane.height;
    ctx.reset();
    ctx.scale(pane.sx,pane.sy);
    ctx.fillStyle = '#e9f5ff';
    for (const flake of flakes) {
      const y = ((flake.y + cycle * (flake.near ? 2 : 1)) % 1) * (h+12)-6;
      const x = flake.x*w + (flake.near ? 12 : 5)*Math.sin(tau*(cycle+flake.drift)+y*.007);
      ctx.globalAlpha = flake.alpha;
      ctx.beginPath();
      ctx.ellipse(x,y,flake.size*.76,flake.size*(flake.near?1.7:1.1),-.24,0,tau);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = 'destination-in';
    ctx.drawImage(glass,0,0,w,h);
  }
  function drawFire(cycle) {
    const ctx = hearth.ctx, source = hearth.source, w = hearth.width, h = hearth.height;
    const phase = tau*cycle;
    ctx.reset();
    ctx.scale(hearth.sx,hearth.sy);
    // Warp the photographed flame tongues in thin overlapping strips. Logs,
    // the fireplace frame and the rest of the room stay registered.
    for (let y = 0; y < h; y+=2) {
      const lift = Math.sin(Math.PI*y/h);
      const sway = lift*(3.2*Math.sin(phase*11-y*.044)+1.7*Math.sin(phase*17-y*.091));
      const rise = lift*(2.6*Math.sin(phase*13-y*.051)+1.3*Math.sin(phase*7));
      ctx.drawImage(source, 0, hearth.sy*Math.max(0, Math.min(h-3,y+rise)), source.width, 3*hearth.sy, sway, y, w, 3);
    }
    ctx.globalCompositeOperation='screen';
    ctx.fillStyle='rgba(253,143,43,' + (.065+.044*Math.sin(phase*13)+.020*Math.sin(phase*7)) + ')';
    ctx.fillRect(0,0,w,h);
    ctx.globalCompositeOperation='destination-in';
    ctx.drawImage(flames,0,0,w,h);
  }
  return cycle => {
    const phase = cycle - Math.floor(cycle);
    drawSnow(phase);
    drawFire(phase);
  };
}
