'use strict';
// Desktop sizes come from the same 4096px Blender artwork as the classic splash.
// The two lettering layers remain registered to the thin gold separator.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require(process.env.TAC9_SHARP || 'sharp');
const assets = path.resolve(process.argv[2] || path.join(__dirname, '../../../../../design-mockups/tac9-honey-globe-splash/assets'));
const out = path.resolve(process.argv[3] || __dirname);
const sizes = [16,20,24,28,32,36,40,48,56,60,64,72,80,96,120,128,144,160,192,224,256];
const sockets = path.join(assets, 'globe-suite-sockets.png');
const type = path.join(assets, 'tac9-suite-lockup.png');
const frames = [];
function disc(n) {
  return Buffer.from('<svg width="'+n+'" height="'+n+'"><circle cx="50%" cy="50%" r="50%" fill="white"/></svg>');
}
async function art() {
  const w = 4096;
  for (const file of [sockets,type]) {
    const m = await sharp(file).metadata();
    assert.equal(m.width, w); assert.equal(m.height, w);
  }
  // Retain every pixel of the drips in the Blender export.
  const top = await sharp(type).extract({left:432,top:1214,width:3256,height:976}).resize(3570,1112,{fit:'fill'}).png().toBuffer();
  const bottom = await sharp(type).extract({left:624,top:2234,width:2844,height:672}).resize(3390,938,{fit:'fill'}).png().toBuffer();
  return sharp(sockets).ensureAlpha().composite([
    {input:top,left:263,top:1063}, {input:bottom,left:353,top:2234},
    {input:disc(w),blend:'dest-in'}
  ]).png().toBuffer();
}
// At 16px the punctuation is narrower than a pixel. Set TaC9 in the
// original glyphs, bringing back SUITE at 24px and the full name at 32px.
// The two clip paths follow the italic side bearings in the 4K atlas.
async function smallArt(single) {
  const w=1400, h=single?552:397;
  const gapMask=Buffer.from('<svg width="3256" height="976"><path fill="white" d="M0 0H1750L1560 372L1515 576L1605 635L1515 976H0Z M3256 0H2560L2534 401L2554 445L2560 602L2420 720L2375 976H3256Z"/></svg>');
  const glyphs=await sharp(type).extract({left:432,top:1214,width:3256,height:976})
    .composite([{input:gapMask,blend:'dest-in'}]).png().toBuffer();
  const first=await sharp(glyphs).extract({left:0,top:0,width:1740,height:976})
    .resize(930,h,{fit:'fill'}).png().toBuffer();
  const nine=await sharp(glyphs).extract({left:2390,top:0,width:866,height:976})
    .resize(463,h,{fit:'fill'}).png().toBuffer();
  const y=single?417:337;
  const layers=[{input:first,left:45,top:y},{input:nine,left:888,top:y}];
  if(!single) {
    const suite=await sharp(type).extract({left:624,top:2234,width:2844,height:672})
      .resize(1150,333,{fit:'fill'}).png().toBuffer();
    layers.push({input:suite,left:125,top:766});
  }
  layers.push({input:disc(w),blend:'dest-in'});
  return sharp(sockets).resize(w,w).ensureAlpha().composite(layers).png().toBuffer();
}
async function render(src,n) {
  const frame=sharp(src).resize(n,n,{kernel:'lanczos3'});
  if(n<=96) {
    // Preserve transparent edges. White and chrome need contrast where
    // the gold and cobalt reflections share a single Windows screen pixel.
    const [gain,base]=n<=36?[1.45,-19]:n<=64?[1.32,-14]:[1.17,-8];
    frame.linear([gain,gain,gain,1],[base,base,base,0])
      .sharpen({sigma:0.65,m1:1,m2:1.5,x1:3,y2:25,y3:25});
  } else frame.sharpen({sigma:0.58,m1:0.5,m2:1,x1:2,y2:18,y3:18});
  return frame.png().toBuffer();
}
function pack() {
  const directory = Buffer.alloc(6+16*sizes.length);
  directory.writeUInt16LE(1,2);
  directory.writeUInt16LE(sizes.length,4);
  let off=directory.length;
  sizes.forEach((n,i)=>{
    const d=6+16*i;
    directory[d]=directory[d+1]=n & 255;
    directory.writeUInt16LE(1,d+4);
    directory.writeUInt16LE(32,d+6);
    directory.writeUInt32LE(frames[i].length,d+8);
    directory.writeUInt32LE(off,d+12);
    off+=frames[i].length;
  });
  return Buffer.concat([directory,...frames]);
}
async function main() {
  const master=await art();
  fs.mkdirSync(out,{recursive:true});
  await sharp(master).resize(1536,1536).png().toFile(path.join(out,'TaC9-Suite-Emblem.png'));
  const tiny=await smallArt(true), small=await smallArt(false);
  for (const n of sizes) {
    const frame=await render(n<24?tiny:n<32?small:master,n);
    const {data,info}=await sharp(frame).raw().toBuffer({resolveWithObject:true});
    assert.equal(info.width,n); assert.equal(info.height,n);
    assert.equal(info.channels,4);
    assert.equal(data[3],0);
    assert.ok(data[4*((n>>1)*n+(n>>1))+3]>=250);
    frames.push(frame);
  }
  const ico=pack();
  fs.writeFileSync(path.join(out,'TaC9-Suite-Desktop.ico'),ico);
  console.log('Embedded '+sizes.join(', ')+' px in '+ico.length+' bytes');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
