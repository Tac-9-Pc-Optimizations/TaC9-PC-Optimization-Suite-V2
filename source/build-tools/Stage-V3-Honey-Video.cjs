const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const project=path.resolve(__dirname,'..');
const packageRoot=path.join(project,'build/v3/payload/TaC9');
const target=path.join(packageRoot,'PremiumUI/honey-splash');
const source=path.join(project,'src/honey-assets');
const movie=path.join(source,'honey-startup-1080p60.mp4');
const info=JSON.parse(fs.readFileSync(path.join(source,'honey-startup-video.json'),'utf8'));
const idleInfo=JSON.parse(fs.readFileSync(path.join(source,'honey-idle-slow-video.json'),'utf8'));
const highInfo=JSON.parse(fs.readFileSync(path.join(source,'honey-startup-1440p-video.json'),'utf8'));
const highIdleInfo=JSON.parse(fs.readFileSync(path.join(source,'honey-idle-slow-1440p-video.json'),'utf8'));
const uhdInfo=JSON.parse(fs.readFileSync(path.join(source,'honey-startup-2160p-video.json'),'utf8'));
const uhdIdleInfo=JSON.parse(fs.readFileSync(path.join(source,'honey-idle-slow-2160p-video.json'),'utf8'));
for(const [metadata,width,height,frames,filename]of [
 [info,1920,1080,591,'honey-startup-1080p60.mp4'],[idleInfo,1920,1080,480,'honey-idle-slow-1080p60.mp4'],
 [highInfo,2560,1440,591,'honey-startup-1440p60.mp4'],[highIdleInfo,2560,1440,480,'honey-idle-slow-1440p60.mp4'],
 [uhdInfo,3840,2160,591,'honey-startup-2160p60.mp4'],[uhdIdleInfo,3840,2160,480,'honey-idle-slow-2160p60.mp4']
]){
 assert.equal(metadata.width,width);assert.equal(metadata.height,height);assert.equal(metadata.frames,frames);assert.equal(metadata.fps,60);
 assert.equal(metadata.productionReady,true,'Only complete high-quality exports may be packaged');
 assert.equal(metadata.durationSeconds,frames/60);assert.ok(fs.statSync(path.join(source,filename)).size>1000000);
 assert.equal(metadata.bytes,fs.statSync(path.join(source,filename)).size,'Movie and metadata must come from the same export');
 if(frames===480){assert.equal(metadata.waitTime,3.5);assert.equal(metadata.seamlessRotationLoop,true);}
}
for(const file of ['honey-startup-poster.jpg','honey-startup-poster-1440.jpg','honey-startup-poster-2160.jpg','honey-startup-backdrop.png'])assert.ok(fs.statSync(path.join(source,file)).size>0);
const christmasSource=path.join(project,'src/christmas-media');
const christmasFiles=[
 'christmas-santa-invitation.wav','christmas-santa-invitation.json',
 'christmas-open-claret.webp','christmas-open-evergreen.webp','christmas-open-tartan.webp',
 'christmas-sleigh-team.webp','christmas-sleigh-back.webp','christmas-sleigh-away.webp',
 'christmas-sleigh-out.webm','christmas-sleigh-back.webm','christmas-sleigh-away.webm',
].map(name=>[name,name]);
let christmasArtworkDigest;
let christmasGiftArtworkDigest;
const christmasBackdropDigest=createHash('sha256')
 .update(fs.readFileSync(path.join(project,'src/christmas-studio/christmas-gift-tree-4k.webp'))).digest('hex');
const couponName='christmas-coupon.webp';
const seasonalArtwork=path.resolve(project,'../../design-mockups/tac9-blender-ui-test/assets');
const christmasCouponDigest=createHash('sha256')
 .update(fs.readFileSync(path.join(seasonalArtwork,couponName))).digest('hex');
const finaleArt=createHash('sha256');
for(const name of ['christmas-claim-room.webp','christmas-claim-lights.webp','christmas-claim-star.webp']){
 finaleArt.update(name).update(fs.readFileSync(path.join(seasonalArtwork,name)));
}
const finaleArtworkDigest=finaleArt.digest('hex');
const workspaceCouponDigest=createHash('sha256')
 .update(fs.readFileSync(path.join(packageRoot,'PremiumUI/assets',couponName))).digest('hex');
assert.equal(workspaceCouponDigest,christmasCouponDigest,'Staged Home artwork differs from the source');
const giftPasses=path.join(project,'test-artifacts/christmas-2026/cycles/gifts');
const giftManifest=path.join(giftPasses,'gifts.json');
if(fs.existsSync(giftManifest)){
 const geometry=JSON.parse(fs.readFileSync(giftManifest,'utf8'));
 assert.equal(geometry.gifts.length,3);
 assert.equal(geometry.frames,49);
 const hash=createHash('sha256').update(JSON.stringify(geometry));
 for(let gift=0;gift<geometry.gifts.length;gift++){
  for(let pose=0;pose<geometry.frames;pose++){
   const name=gift+'/pose-'+String(pose).padStart(2,'0')+'.png';
   hash.update(name).update(fs.readFileSync(path.join(giftPasses,name)));
  }
 }
 christmasGiftArtworkDigest=hash.digest('hex');
}
for(const height of [1080,1440,2160]){
 const suffix=height===1080?'':'-'+height;
 for(const selectedGift of [null,'claret','evergreen','tartan']){
  const stem=selectedGift?'christmas-pick-'+selectedGift:'christmas-idle';
  const frames=selectedGift?288:480;
  const name=stem+'-'+height+'p60.mp4';
  const metaName=stem+(height===1080?'':'-'+height+'p')+'-video.json';
  const meta=JSON.parse(fs.readFileSync(path.join(christmasSource,metaName),'utf8'));
  assert.equal(meta.scene,'christmas');
  assert.equal(meta.inlay,'candy');
  assert.equal(meta.ornamentRenderer,'Blender Cycles turntable','Christmas media must include the release ornament');
  assert.equal(meta.snowBehindLettering,true,'Christmas snow must use the ornament face matte');
  assert.equal(meta.giftsClosedDuringWait,true,'Gifts must stay closed during the slow waiting spin');
  assert.equal(meta.giftRenderer,'Blender Cycles gift passes','Photo studio presents must use the physical Blender gift renders');
  assert.match(meta.giftArtworkDigest,/^[a-f0-9]{64}$/);
  if(christmasGiftArtworkDigest===undefined)christmasGiftArtworkDigest=meta.giftArtworkDigest;
  assert.equal(meta.giftArtworkDigest,christmasGiftArtworkDigest,'Every film must use the same rendered gift passes');
  assert.equal(meta.selectedGift,selectedGift,'Christmas film selects the wrong present');
  assert.deepEqual(meta.openedGifts,selectedGift?[selectedGift]:[],'Only the chosen present may open');
  assert.deepEqual(meta.giftOpenTimes,selectedGift?[.45]:[],'The chosen gift must open after selection and the idle gifts must stay closed');
  if(selectedGift){
   assert.deepEqual(meta.finale,{startsAt:1.23,fullAt:2.80,starAt:3.10,homeAt:3.55,artworkDigest:finaleArtworkDigest},'The selected film must reveal the star-lit room on cue');
   assert.equal(meta.observedGiftOpenTimes.length,1);
   assert.ok(Math.abs(meta.observedGiftOpenTimes[0]-.45)<=1/60+.0001,'The selected gift missed its observed opening cue');
   assert.equal(meta.awardSurface,'home');
   assert.equal(meta.couponLeftGiftAt,null);
   assert.equal(meta.couponCenteredAt,null);
  }else{
   assert.equal(meta.finale,undefined,'The closed-gift waiting film must not show the finale');
   assert.deepEqual(meta.observedGiftOpenTimes,[]);
   assert.equal(meta.couponLeftGiftAt,null);
   assert.equal(meta.couponCenteredAt,null);
  }
  assert.equal(meta.angularSamples,360);
  assert.equal(meta.turntableResolution,2048);
  assert.match(meta.artworkDigest,/^[a-f0-9]{64}$/);
  assert.equal(meta.backdropDigest,christmasBackdropDigest,'Christmas video does not include the current winter background');
  assert.equal(meta.couponDigest,null,'Printed coupons are opened exclusively in Home');
  assert.equal(meta.claimCode,null,'An opening film must never expose a claim code');
  if(christmasArtworkDigest===undefined)christmasArtworkDigest=meta.artworkDigest;
  assert.equal(meta.artworkDigest,christmasArtworkDigest,'Christmas movies must come from the same ornament and snow mattes');
  assert.equal(meta.width,height===1440?2560:height===2160?3840:1920);
  assert.equal(meta.height,height);
  assert.equal(meta.fps,60);
  assert.equal(meta.frames,frames);
  assert.equal(meta.durationSeconds,frames/60);
  assert.equal(meta.productionReady,true);
  assert.equal(meta.bytes,fs.statSync(path.join(christmasSource,name)).size);
  if(!selectedGift)assert.equal(meta.seamlessRotationLoop,true);
  christmasFiles.push([name,stem+suffix+'.mp4']);
 }
 christmasFiles.push(['christmas-startup-poster'+suffix+'.jpg','christmas-poster'+suffix+'.jpg']);
}
for(const [name] of christmasFiles){
 const input=fs.statSync(path.join(christmasSource,name));
 assert.ok(input.isFile()&&input.size>0,'Missing Christmas startup media: '+name);
}
assert.ok(target.startsWith(packageRoot+path.sep)&&!fs.lstatSync(target).isSymbolicLink());
fs.rmSync(target,{recursive:true});fs.mkdirSync(target);
for(const file of ['index.html','player.js','christmas-player.js'])fs.copyFileSync(path.join(project,'src/honey-video',file),path.join(target,file));
fs.copyFileSync(path.join(project,'src/christmas-studio/picker-motion.js'),path.join(target,'picker-motion.js'));
require('./Stage-Christmas-Snow.cjs')(project,target);
for(const height of [1080,1440,2160]){
 const suffix=height===1080?'':'-'+height;
 for(const [from,to]of [['honey-startup-'+height+'p60.mp4','honey'+suffix+'.mp4'],['honey-idle-slow-'+height+'p60.mp4','idle'+suffix+'.mp4'],['honey-startup-poster'+suffix+'.jpg','poster'+suffix+'.jpg']])
  fs.copyFileSync(path.join(source,from),path.join(target,to));
}
fs.copyFileSync(path.join(source,'honey-startup-backdrop.png'),path.join(target,'backdrop.png'));
for(const [from,to] of christmasFiles){
 fs.copyFileSync(path.join(christmasSource,from),path.join(target,to));
}
const sceneSource=path.resolve(project,'../../design-mockups/tac9-honey-globe-splash');
fs.mkdirSync(path.join(target,'assets'));
for(const name of ['timing.js','glass-honey.js','assets/glass-honey-atlas.png','assets/glass-honey-atlas-2160.png'])
 fs.copyFileSync(path.join(sceneSource,name),path.join(target,name));
const index=path.join(packageRoot,'PremiumUI/index.html');
let html=fs.readFileSync(index,'utf8');
if(!html.includes('initializeWorkspaceSpheres')){
 const start=html.indexOf('    window.tac9Spheres = {');
 const end=html.indexOf('    window.ensureTaC9SocialSpheres',start);
 assert.ok(start>0&&end>start,'Workspace globe initialization contract missing');
 const original=html.slice(start,end);
 html=html.slice(0,start)+`    window.tac9Spheres = {};
    const classicSpheresAvailable = () => document.documentElement.dataset.tac9Theme !== 'christmas' && !window.TaC9Splash?.state.failed;
    function initializeWorkspaceSpheres() {
      if(!classicSpheresAvailable() || window.tac9Spheres.title)return;
${original}
    }
    addEventListener('tac9-startup-complete',initializeWorkspaceSpheres,{once:true});
    addEventListener('tac9:appearancechange', () => {
      if(document.body.classList.contains('booting') || !classicSpheresAvailable())return;
      initializeWorkspaceSpheres();
      if(document.querySelector('.view.active[data-screen="socials"]'))window.ensureTaC9SocialSpheres?.();
    });
    if(!document.body.classList.contains('booting'))initializeWorkspaceSpheres();
`+html.slice(end);
 html=html.replace("document.getElementById('bootSplash')?.remove();","document.getElementById('bootSplash')?.remove();\nwindow.dispatchEvent(new CustomEvent('tac9-startup-complete'));");
 html=html.replace('if (window.tac9Spheres.socialDiscord) return;','if (window.tac9Spheres.socialDiscord || !classicSpheresAvailable()) return;');
 fs.writeFileSync(index,html);
}
const manifestFile=path.join(packageRoot,'honey-branding-manifest.json');
const manifest=JSON.parse(fs.readFileSync(manifestFile,'utf8'));
manifest.revision=6;manifest.startupPlayback='Native 2160p60, 1440p60 and 1080p60. Following native readiness, the globe spins up and honey slides down the glass over the live workspace.';manifest.media=info;manifest.waitingMedia=idleInfo;manifest.highResolutionMedia=highInfo;manifest.highResolutionWaitingMedia=highIdleInfo;manifest.ultraResolutionMedia=uhdInfo;manifest.ultraResolutionWaitingMedia=uhdIdleInfo;
manifest.productionHoneyThreeRuntimeRemoved=true;
manifest.christmasStartupMedia=christmasFiles.map(([,name])=>name);
manifest.christmasArtworkSha256=christmasArtworkDigest;
manifest.christmasBackdropSha256=christmasBackdropDigest;
manifest.christmasCouponSha256=christmasCouponDigest;
manifest.christmasFinaleArtworkSha256=finaleArtworkDigest;
manifest.christmasGiftArtworkSha256=christmasGiftArtworkDigest;
fs.writeFileSync(manifestFile,JSON.stringify(manifest,null,2));
console.log(JSON.stringify({productionVideoStaged:true,videoBytes:fs.statSync(movie).size,heavyStartupRendererRemoved:true}));
