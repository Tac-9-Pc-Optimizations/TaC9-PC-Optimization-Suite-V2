import {DURATION,storyTime,playbackTime} from './timing.js';
const video=document.getElementById('scene');
const idle=document.getElementById('idleScene');
const WAIT_TIME=3.5;
const params=new URLSearchParams(location.search);
const embedded=params.has('suite');
const physicalScale=Math.max(1,window.devicePixelRatio||1);
let highResolution=innerWidth*physicalScale>1920||innerHeight*physicalScale>1080;
let ready=false,announced=false,playing=false,completed=false,failed=false,disposed=false,hostReady=!embedded,waitingForHost=false;
let handoffRequested=false,revealStarted=false,frames=0,lastTime=0,lastAdvance=performance.now(),idleCycles=0,previousIdle=0,resuming=false,launchMatched=false;
let recovering=false,fallbackUsed=false,mediaGeneration=0;
const callbacks=new Map();
const renderMode=()=>highResolution?'pre-rendered-1440p60':'pre-rendered-1080p60';
const activeVideo=()=>waitingForHost&&!resuming?idle:video;
const notify=command=>{const message={source:'tac9-honey-globe',command};if(embedded)parent.postMessage(message,location.origin);};
function cancelObservation(){for(const [media,id] of callbacks){media.cancelVideoFrameCallback?.(id);}callbacks.clear();}
function fail(reason){
 if(failed||disposed)return;failed=true;playing=false;video.pause();idle.pause();video.dataset.failure=reason;notify('fallback-ready');
}
function mediaFailure(reason){
 if(failed||disposed||recovering)return;
 if(highResolution&&!fallbackUsed){recoverAt1080(reason);return;}
 fail(reason);
}
function loadAt(media,source,time){
 return new Promise((resolve,reject)=>{
  let timer;
  const clean=()=>{clearTimeout(timer);media.removeEventListener('loadeddata',loaded);media.removeEventListener('seeked',seeked);media.removeEventListener('error',error);};
  const done=()=>{clean();resolve();};
  const error=()=>{clean();reject(new Error('1080p-media-unavailable'));};
  const seeked=()=>done();
  const loaded=()=>{
   if(time<=0){done();return;}
   media.addEventListener('seeked',seeked,{once:true});
   media.currentTime=Math.min(time,Math.max(0,(media.duration||DURATION)-.03));
  };
  media.addEventListener('loadeddata',loaded,{once:true});media.addEventListener('error',error,{once:true});
  timer=setTimeout(()=>{clean();reject(new Error('1080p-recovery-timeout'));},4000);
  media.src=source;media.load();
 });
}
async function recoverAt1080(reason){
 if(recovering||fallbackUsed||failed||disposed)return;
 recovering=true;fallbackUsed=true;highResolution=false;mediaGeneration++;
 const mainTime=video.currentTime,idleTime=idle.currentTime;
 const mainRate=video.playbackRate,idleRate=idle.playbackRate;
 video.pause();idle.pause();cancelObservation();clearTimeout(loading);
 video.dataset.qualityFallback=reason;video.poster='poster.jpg';video.dataset.renderMode=renderMode();
 // Both movies share exactly the same timeline. Resume at the saved phase; never replay the opening.
 try{
  await Promise.all([loadAt(video,'honey.mp4',mainTime),loadAt(idle,'idle.mp4',idleTime)]);
  if(disposed||failed)return;
  video.playbackRate=mainRate;idle.playbackRate=idleRate;resuming=false;
  previousIdle=idle.currentTime;lastTime=-1;lastAdvance=performance.now();recovering=false;
  idle.style.opacity=waitingForHost?'1':'0';
  if(!announced)await present();else{observe(video);observe(idle);}
  if(playing)await activeVideo().play();
  if(waitingForHost&&hostReady)desktopReady();
  update();
 }catch(error){recovering=false;fail(error.message||'1080p-recovery-failed');}
 finally{recovering=false;}
}
function complete(){if(completed||failed||disposed)return;completed=true;playing=false;notify('handoff-complete');}
async function beginIdle(){
 if(waitingForHost||failed||disposed||recovering)return;
 const generation=mediaGeneration;
 waitingForHost=true;video.pause();
 lastTime=-1;lastAdvance=performance.now();previousIdle=0;
 try{idle.currentTime=0;await idle.play();if(generation===mediaGeneration&&!failed&&!disposed)idle.style.opacity='1';}catch(error){if(generation===mediaGeneration)mediaFailure(error.name||'idle-playback-blocked');}
}
async function resume(){
 if(resuming||failed||disposed||recovering)return;resuming=true;
 const generation=mediaGeneration;
 let timeout;lastTime=-1;lastAdvance=performance.now();
 try{
  launchMatched=true;video.playbackRate=4;
  await Promise.race([video.play(),new Promise((resolve,reject)=>{timeout=setTimeout(()=>reject(new Error('resume-timeout')),1500);})]);
  // Covered video surfaces may not receive a compositor callback; never wait on it indefinitely.
  await Promise.race([new Promise(resolve=>video.requestVideoFrameCallback?video.requestVideoFrameCallback(resolve):requestAnimationFrame(resolve)),new Promise(resolve=>setTimeout(resolve,120))]);
  if(failed||disposed||generation!==mediaGeneration)return;
  waitingForHost=false;idle.pause();idle.style.opacity='0';lastTime=-1;lastAdvance=performance.now();
 }catch(error){if(generation===mediaGeneration)mediaFailure(error.name||'resume-playback-blocked');}
 finally{clearTimeout(timeout);if(generation===mediaGeneration)resuming=false;}
}
function update(){
 if(disposed||failed||recovering)return;
 const age=storyTime(video.currentTime);
 video.dataset.frames=String(++frames);video.dataset.time=video.currentTime.toFixed(3);video.style.opacity='1';
 video.dataset.phase=age<1.65?'arrival':age<4.4?'honey':age<8.6?'gather':age<10.2?'burst':age<13.25?'enter':'complete';
 video.dataset.frontCentered=String(age>=10.2);video.dataset.renderMode=renderMode();
 const active=activeVideo();
 if(active.currentTime!==lastTime){lastTime=active.currentTime;lastAdvance=performance.now();}
 if(age>=3.4&&!handoffRequested){handoffRequested=true;notify('handoff-request');}
 if(launchMatched){
  const speed=.78+(10-.78)/(5.9-WAIT_TIME)*Math.max(0,video.currentTime-WAIT_TIME);
  video.playbackRate=Math.max(1,Math.PI/speed);
  if(video.playbackRate===1)launchMatched=false;
 }
 if(embedded&&!hostReady&&!waitingForHost&&video.currentTime>=WAIT_TIME)beginIdle();
 if(waitingForHost){
  const wrapped=idle.currentTime<previousIdle-.5;
  if(wrapped)idleCycles++;
  previousIdle=idle.currentTime;
  if(hostReady&&wrapped)resume();
 }
 if(hostReady&&age>=12.2&&!revealStarted){revealStarted=true;notify('reveal-start');}
 if(!waitingForHost&&(video.ended||video.currentTime>=Math.min(video.duration||DURATION,DURATION)-.025))complete();
}
function observe(media){
 if(!media.requestVideoFrameCallback)return;
 const generation=mediaGeneration;
 const onFrame=()=>{if(generation!==mediaGeneration)return;update();if(!disposed&&!failed&&!recovering)callbacks.set(media,media.requestVideoFrameCallback(onFrame));};
 callbacks.set(media,media.requestVideoFrameCallback(onFrame));
}
async function play(){
 if(failed||disposed||completed)return;playing=true;lastAdvance=performance.now();
 if(recovering)return;
 const generation=mediaGeneration;
 try{await video.play();}catch(error){if(generation===mediaGeneration)mediaFailure(error.name||'playback-blocked');}
}
function stop(){disposed=true;playing=false;mediaGeneration++;clearInterval(watchdog);clearTimeout(loading);cancelObservation();for(const media of [video,idle]){media.pause();media.removeAttribute('src');media.load();}}
async function present(){
 if(announced||failed||disposed||recovering)return;ready=true;clearTimeout(loading);update();
 const generation=mediaGeneration;
 await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
 if(announced||disposed||failed||recovering||generation!==mediaGeneration)return;announced=true;notify('scene-ready');observe(video);observe(idle);
 if(!embedded)play();
}
video.addEventListener('loadeddata',present);
video.addEventListener('timeupdate',update);
idle.addEventListener('timeupdate',update);
video.addEventListener('ended',()=>{if(!recovering){update();complete();}});
video.addEventListener('error',()=>mediaFailure('media-unavailable'));
idle.addEventListener('error',()=>{if(highResolution||waitingForHost)mediaFailure('idle-media-unavailable');});
// Leave the 4-second compatibility reload and presentation inside the parent's 10-second startup bound.
const loading=setTimeout(()=>mediaFailure('media-load-timeout'),5000);
const watchdog=setInterval(()=>{
 if(disposed||failed||recovering||document.hidden||!playing)return;
 if(performance.now()-lastAdvance>2500)mediaFailure('media-stalled');
},300);
addEventListener('visibilitychange',()=>{lastAdvance=performance.now();});
addEventListener('message',event=>{
 if(event.source!==parent||event.origin!==location.origin||event.data?.source!=='tac9-suite-honey-host')return;
 if(event.data.command==='begin')play();
 if(event.data.command==='desktop-ready')desktopReady();
 if(event.data.command==='dispose')stop();
});
function desktopReady(){
 hostReady=true;
 if(waitingForHost&&!recovering){
  const start=performance.now(),from=idle.playbackRate;
  const accelerate=now=>{
   if(disposed||failed||recovering||!waitingForHost)return;
   const t=Math.min(1,(now-start)/350);idle.playbackRate=from+(4-from)*t*t*(3-2*t);
   if(t<1)requestAnimationFrame(accelerate);
  };
  requestAnimationFrame(accelerate);
 }
 update();
}
window.TaC9HoneySplash={
 play,pause(){playing=false;video.pause();idle.pause();},stop,
 seek(value){video.currentTime=Math.max(0,Math.min(DURATION,Number(value)));update();},
 seekStage(value){this.seek(playbackTime(value));},
 desktopReady,
 get state(){return {ready,playing,completed,failed,frames,time:video.currentTime,duration:DURATION,storyTime:storyTime(video.currentTime),autoReplay:false,renderMode:renderMode(),recovering,fallbackUsed,hostReady,waitingForHost,idleTime:idle.currentTime,idleCycles,spinMode:waitingForHost?(hostReady?'accelerating':'slow-wait'):hostReady&&video.currentTime>WAIT_TIME?'fast-sequence':'opening',activePaused:activeVideo().paused,errors:[]};}
};
video.poster=highResolution?'poster-1440.jpg':'poster.jpg';
video.src=highResolution?'honey-1440.mp4':'honey.mp4';
idle.src=highResolution?'idle-1440.mp4':'idle.mp4';
video.load();idle.load();
if(video.readyState>=2)present();
