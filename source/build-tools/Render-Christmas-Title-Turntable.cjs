const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

// Use the existing 360 photographed angles from the Suite's Blender Cycles ornament master.
// Arguments allow the original render, output assets and FFmpeg binary to live outside this checkout.
const project = path.resolve(__dirname, '..');
const workspace = path.resolve(project, '../..');
const frames = process.argv[2] || path.join(project, 'test-artifacts/christmas-2026/cycles/atelier/turntable');
const assets = process.argv[3] || path.join(workspace, 'design-mockups/tac9-blender-ui-test/assets');
const ffmpeg = process.argv[4] || path.join(workspace, 'tools/video-inspection/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe');
const meta = JSON.parse(fs.readFileSync(path.join(frames, 'turntable.json'), 'utf8'));
if (meta.count !== 360 || meta.width !== 2048 || meta.height !== 2048 || meta.renderer !== 'Blender Cycles')
  throw new Error('Expected the 2048-pixel Cycles turntable with 360 angles.');
const size = 320;
const crop = { left:104, top:76, width:1840, height:1840 };
async function render() {
  const sharp = require('sharp');
  await sharp(path.join(frames, 'frame-0000.png')).extract(crop).resize(size,size,{kernel:'lanczos3'})
    .sharpen(.6).webp({quality:96,alphaQuality:100}).toFile(path.join(assets,'christmas-title-poster.webp'));
  execFileSync(ffmpeg, ['-hide_banner','-loglevel','error','-y','-threads','5','-framerate','30','-start_number','0',
    '-i',path.join(frames,'frame-%04d.png'),'-vf',`crop=${crop.width}:${crop.height}:${crop.left}:${crop.top},scale=${size}:${size}:flags=lanczos,setsar=1,format=yuva420p`,
    '-frames:v',String(meta.count),'-an','-c:v','libvpx-vp9','-crf','17','-b:v','0','-pix_fmt','yuva420p','-row-mt','1','-threads','5',
    '-auto-alt-ref','0','-cpu-used','4','-deadline','good','-g','90',path.join(assets,'christmas-title-turntable.webm')],
    {stdio:'inherit',windowsHide:true});
}
render().catch(error=>{console.error(error); process.exitCode=1;});
