// Register the two photographic workstation edits against the tree lights,
// ornament hanger and hearth from the original production plates.
const path = require('node:path');
const sharp = require('sharp');
const project = path.resolve(__dirname, '..');
const input = process.argv[2] || path.join(project, 'test-artifacts/christmas-2026/pc-r4');
const width = 3840, height = 2160;
const clamp = x => Math.max(0, Math.min(1, x));
function smooth(start, end, value) {
  const t = clamp((value - start) / (end - start));
  return t * t * (3 - 2 * t);
}
async function plate(name, destination) {
  const original = await sharp(path.join(input, name + '-registered-original.webp'))
    .resize(width,height,{fit:'fill'}).removeAlpha().raw().toBuffer();
  const edit = await sharp(path.join(input, name + '-photograph.png'))
    .resize(width,height,{fit:'fill',kernel:'lanczos3'}).sharpen({sigma:.72,m1:.74,m2:1.25}).removeAlpha().raw().toBuffer();
  for (let y=0;y<height;y++) for (let x=0;x<width;x++) {
    const u=x/width, v=y/height;
    let weight;
    if (name==='picker') {
      // The entire desk and its reflected light live on the right. Preserve all
      // the original detail and pixel registration on the main tree/left wall.
      weight=smooth(.572,.630,u);
    } else {
      const desk=smooth(.674,.708,u);
      // Remove the photographed packages. Three registered Cycles passes now
      // depict the actual selected-open and two closed gifts on this skirt.
      const skirt=smooth(.742,.793,v)*smooth(.21,.27,u)*(1-smooth(.731,.78,u));
      weight=Math.max(desk,skirt);
    }
    const i=(y*width+x)*3;
    for(let c=0;c<3;c++) original[i+c]=Math.round(original[i+c]+(edit[i+c]-original[i+c])*weight);
  }
  await sharp(original,{raw:{width,height,channels:3}}).webp({quality:94,effort:6,smartSubsample:true}).toFile(destination);
}
Promise.all([
  plate('picker',path.join(project,'src/christmas-studio/christmas-gift-tree-4k.webp')),
  plate('finale',path.resolve(project,'../../design-mockups/tac9-blender-ui-test/assets/christmas-claim-room.webp'))
]).catch(e=>{console.error(e);process.exitCode=1;});
