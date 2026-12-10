const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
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
assert.ok(target.startsWith(packageRoot+path.sep)&&!fs.lstatSync(target).isSymbolicLink());
fs.rmSync(target,{recursive:true});fs.mkdirSync(target);
for(const file of ['index.html','player.js'])fs.copyFileSync(path.join(project,'src/honey-video',file),path.join(target,file));
for(const height of [1080,1440,2160]){
 const suffix=height===1080?'':'-'+height;
 for(const [from,to]of [['honey-startup-'+height+'p60.mp4','honey'+suffix+'.mp4'],['honey-idle-slow-'+height+'p60.mp4','idle'+suffix+'.mp4'],['honey-startup-poster'+suffix+'.jpg','poster'+suffix+'.jpg']])
  fs.copyFileSync(path.join(source,from),path.join(target,to));
}
fs.copyFileSync(path.join(source,'honey-startup-backdrop.png'),path.join(target,'backdrop.png'));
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
    function initializeWorkspaceSpheres() {
      if(window.TaC9Splash?.state.failed)return;
${original}
    }
    addEventListener('tac9-startup-complete',initializeWorkspaceSpheres,{once:true});
    if(!document.body.classList.contains('booting'))initializeWorkspaceSpheres();
`+html.slice(end);
 html=html.replace("document.getElementById('bootSplash')?.remove();","document.getElementById('bootSplash')?.remove();\nwindow.dispatchEvent(new CustomEvent('tac9-startup-complete'));");
 html=html.replace('if (window.tac9Spheres.socialDiscord) return;','if (window.tac9Spheres.socialDiscord || window.TaC9Splash?.state.failed) return;');
 fs.writeFileSync(index,html);
}
const manifestFile=path.join(packageRoot,'honey-branding-manifest.json');
const manifest=JSON.parse(fs.readFileSync(manifestFile,'utf8'));
manifest.revision=6;manifest.startupPlayback='Native 2160p60, 1440p60 and 1080p60. Following native readiness, the globe spins up and honey slides down the glass over the live workspace.';manifest.media=info;manifest.waitingMedia=idleInfo;manifest.highResolutionMedia=highInfo;manifest.highResolutionWaitingMedia=highIdleInfo;manifest.ultraResolutionMedia=uhdInfo;manifest.ultraResolutionWaitingMedia=uhdIdleInfo;
manifest.productionHoneyThreeRuntimeRemoved=true;
fs.writeFileSync(manifestFile,JSON.stringify(manifest,null,2));
console.log(JSON.stringify({productionVideoStaged:true,videoBytes:fs.statSync(movie).size,heavyStartupRendererRemoved:true}));
