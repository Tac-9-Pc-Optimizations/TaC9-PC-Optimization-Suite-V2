import {giftEntryTime} from './picker-motion.js';
const params=new URLSearchParams(location.search);
const embedded=params.has('suite');
const first=params.get('giftMode')!=='returning';
const still=params.has('static');
let movie=document.getElementById('scene'),idle=document.getElementById('idleScene');
const surface=document.getElementById('movieSurface');
const buttons=document.getElementById('previewChoices'),ids=['claret','evergreen','tartan'];
document.getElementById('glassHoney').remove();
const pixels=[innerWidth,innerHeight].map(n=>n*(devicePixelRatio||1));
const startTier=pixels[0]>2560||pixels[1]>1440?2160:pixels[0]>1920||pixels[1]>1080?1440:1080;
const tiers=[2160,1440,1080].filter(t=>t<=startTier);
const url=(name,tier,ext)=>name+(tier===1080?'':'-'+tier)+'.'+ext;
let disposed=false,ready=false,started=false,hostReady=!embedded,offered=false,selected=null,skipped=false;
const openingMotionSeconds=first?5.5:9;
let visibleMotion=0,previousSample=null;
let branchStarted=false,revealing=false,completed=false,staticMode=still,recoveringBranch=false;
let activeTier=startTier,idleGeneration=0,frame=0,lastTime=0,lastAdvance=0,frames=0,fadeTimer;
let idlePainted=false,idleLastTime=0,idleLastAdvance=0,idleCycles=0,failed=false,firstFramePainted=false;
let selectionWarm=null,tierCandidate=null,qualitySample=null,badWindows=0;
let branchFrameTime=null;
let couponEmerging=false;
const qualityChanges=[];
const timers=new Set();
const wait=ms=>new Promise(resolve=>{const id=setTimeout(()=>{timers.delete(id);resolve();},ms);timers.add(id);});
const notify=(command,details={})=>{
  if(embedded&&!disposed)parent.postMessage({source:'tac9-honey-globe',command,...details},location.origin);
};
const detail=()=>({gift:selected,skipped,returning:!first,static:staticMode});
function mediaFallback(reason){
  if(failed||disposed||completed)return;
  failed=true;staticMode=true;idle.pause();movie.pause();
  idle.style.opacity='0';movie.style.opacity='0';
  notify('fallback-ready',{...detail(),reason});
  if(!embedded){if(first&&!selected&&!skipped)offer();else if(revealing)finish();else dissolve();}
}
function offer(){
  if(!first||offered||!ready||!started||disposed)return;
  offered=true;notify('gift-choices-ready',detail());
  if(!embedded&&!selected&&!skipped)buttons.hidden=false;
}
function choose(gift){
  if(!first||selected||skipped||completed||disposed||!ids.includes(gift))return;
  selected=gift;buttons.hidden=true;movie.dataset.selectedGift=gift;
  if(!staticMode){
    const tier=activeTier;
    selectionWarm={tier,done:load(movie,url('christmas-pick-'+gift,tier,'mp4'),tier>1080?2200:3500).then(()=>true,()=>false)};
  }
  advance();
}
function skip(){
  if(selected||skipped||completed||disposed)return;
  skipped=true;buttons.hidden=true;advance();
}
function reveal(){
  if(revealing||disposed)return;
  revealing=true;notify('reveal-start',detail());
}
function finish(){
  if(completed||disposed)return;
  reveal();completed=true;if(!embedded)surface.style.opacity='0';idle.pause();movie.pause();
  buttons.hidden=true;cancelAnimationFrame(frame);notify('handoff-complete',detail());
}
function dissolve(){
  if(disposed||completed||revealing)return;
  reveal();
  const ms=480;
  if(!embedded){surface.style.transition='opacity '+ms+'ms ease';surface.style.opacity='0';}
  fadeTimer=setTimeout(finish,ms+30);
}
function advance(){
  if(!started||!ready||!hostReady||completed||disposed||revealing)return;
  if(skipped){dissolve();return;}
  if(!staticMode&&visibleMotion<openingMotionSeconds)return;
  if(!first){dissolve();return;}
  if(!selected||branchStarted)return;
  branchStarted=true;
  if(staticMode){dissolve();return;}
  startBranch(tiers.filter(tier=>tier<=activeTier));
}
function load(media,src,timeout){
  return new Promise((resolve,reject)=>{
    let timer;
    function clean(){clearTimeout(timer);media.removeEventListener('loadeddata',ok);media.removeEventListener('error',bad);}
    function ok(){clean();resolve();}
    function bad(){clean();reject(new Error('media-unavailable'));}
    media.addEventListener('loadeddata',ok);media.addEventListener('error',bad);
    timer=setTimeout(bad,timeout);media.src=src;media.load();
  });
}
async function playIdle(remaining=tiers){
  if(staticMode||disposed||completed)return;
  const generation=++idleGeneration;
  for(const tier of remaining){
    if(disposed||completed||generation!==idleGeneration||movie.style.opacity==='1')return;
    try{
      await load(idle,url('christmas-idle',tier,'mp4'),tier>1080?1600:3000);
      if(disposed||completed||generation!==idleGeneration||movie.style.opacity==='1')return;
      await playable(idle);
      if(disposed||completed||generation!==idleGeneration||movie.style.opacity==='1'){idle.pause();return;}
      idle.style.opacity='1';activeTier=tier;idlePainted=true;idleLastTime=idle.currentTime;idleLastAdvance=performance.now();advance();return;
    }catch{if(disposed||completed)return;}
  }
  if(!branchStarted&&!skipped&&generation===idleGeneration)mediaFallback('idle-decode-exhausted');
}
function playable(media){
  return new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>reject(new Error('playback-timeout')),2200);
    media.play().then(resolve,reject).finally(()=>clearTimeout(timer));
  });
}
async function startBranch(remaining=tiers,at=0){
  if(disposed||completed)return;
  recoveringBranch=true;
  for(const tier of remaining){
    try{
      if(disposed||completed)return;
      if(selectionWarm?.tier===tier){
        const warmed=selectionWarm;selectionWarm=null;
        if(!await warmed.done)continue;
      }else await load(movie,url('christmas-pick-'+selected,tier,'mp4'),tier>1080?2200:3500);
      if(disposed||completed)return;
      const entry = at>0 ? at : idlePainted && idle.duration>0 ? giftEntryTime(idle.currentTime / idle.duration) : 0;
      if(entry>0) movie.currentTime=Math.min(entry,4.69);
      await playable(movie);if(disposed||completed)return;
      // Keep the closed room on the lower layer until the new decoder paints a frame.
      await paintedMovieFrame(movie);
      if(disposed||completed)return;
      movie.style.opacity='1';activeTier=tier;idleGeneration++;
      idle.pause();idle.style.opacity='0';lastTime=movie.currentTime;lastAdvance=performance.now();
      recoveringBranch=false;followPresentedFrames(movie);tick();return;
    }catch{if(disposed||completed)return;}
  }
  recoveringBranch=false;mediaFallback('selected-gift-decode-exhausted');
}
async function paintedMovieFrame(media){
  if(!media.requestVideoFrameCallback)return;
  await Promise.race([new Promise(resolve=>media.requestVideoFrameCallback(resolve)),wait(180)]);
}
function followPresentedFrames(media){
  branchFrameTime=media.requestVideoFrameCallback?media.currentTime:null;
  if(!media.requestVideoFrameCallback)return;
  const record=(_,frameInfo)=>{
    if(disposed||completed||media!==movie||recoveringBranch)return;
    branchFrameTime=frameInfo.mediaTime;
    media.requestVideoFrameCallback(record);
  };
  media.requestVideoFrameCallback(record);
}
function removeMedia(media){
  media.pause();media.remove();media.removeAttribute('src');media.load();
}
async function lowerTier(current,kind,tier){
  const from=activeTier,other=current.cloneNode(false);tierCandidate=other;
  other.removeAttribute('id');other.removeAttribute('src');
  other.style.opacity='1';other.style.zIndex='0';other.muted=true;
  surface.prepend(other);
  const cancelled=()=>disposed||completed||failed||revealing||tierCandidate!==other||
    (kind==='idle'?Boolean(selected)||idle!==current:recoveringBranch||movie!==current);
  try{
    const stem=kind==='idle'?'christmas-idle':'christmas-pick-'+selected;
    await load(other,url(stem,tier,'mp4'),2500);
    if(cancelled())return;
    const duration=other.duration;
    if(!Number.isFinite(duration)||duration<=0)return;
    const folded=t=>kind==='idle'?(t+duration)%duration:Math.min(t,duration-.03);
    const offset=(a,b)=>kind==='idle'?((a-b+duration*1.5)%duration)-duration*.5:a-b;
    const reached=new Promise(resolve=>other.addEventListener('seeked',resolve,{once:true}));
    other.currentTime=folded(current.currentTime+.035);
    await Promise.race([reached,wait(450)]);
    if(cancelled())return;
    await playable(other);await paintedMovieFrame(other);
    // A decoder seek can take multiple display frames. Let the hidden decoder catch
    // up to the still-visible movie, without freezing or restarting that original.
    const deadline=performance.now()+1200;
    while(!cancelled()&&performance.now()<deadline){
      const gap=offset(current.currentTime,other.currentTime);
      if(Math.abs(gap)<=.019)break;
      other.playbackRate=1+Math.sign(gap)*Math.min(.55,Math.max(.17,Math.abs(gap)*5));
      await wait(28);
    }
    if(cancelled())return;
    other.playbackRate=1;
    const previousTime=current.currentTime,newTime=other.currentTime;
    const phaseError=Math.abs(offset(newTime,previousTime));
    if(phaseError>.033)return;
    // The replacement is already decoding behind the current opaque movie. Both the id
    // and the painted surface move in one JS task; no transparent or blended in-between.
    other.id=current.id;other.style.removeProperty('z-index');
    if(kind==='idle'){idle=other;idleLastTime=newTime;idleLastAdvance=performance.now();}
    else{movie=other;lastTime=newTime;lastAdvance=performance.now();followPresentedFrames(movie);}
    activeTier=tier;qualitySample=null;badWindows=0;removeMedia(current);
    qualityChanges.push({kind,from,to:tier,previousTime,newTime,phaseError});
  }catch{/* A moving original remains usable when the optional lower-tier preparation fails. */}
  finally{if(other!==movie&&other!==idle)removeMedia(other);if(tierCandidate===other)tierCandidate=null;}
}
function checkPacing(now){
  if(activeTier===1080||tierCandidate||failed||completed||revealing||recoveringBranch||disposed||document.hidden)return;
  const current=branchStarted?movie:idle;
  if(current.paused||!current.getVideoPlaybackQuality||!current.currentSrc||(!branchStarted&&selected))return;
  const sample=current.getVideoPlaybackQuality();
  if(!qualitySample||qualitySample.media!==current||sample.totalVideoFrames<qualitySample.total){
    qualitySample={media:current,time:now,total:sample.totalVideoFrames,drop:sample.droppedVideoFrames};badWindows=0;return;
  }
  if(now-qualitySample.time<1000)return;
  const count=sample.totalVideoFrames-qualitySample.total,dropped=sample.droppedVideoFrames-qualitySample.drop;
  qualitySample={media:current,time:now,total:sample.totalVideoFrames,drop:sample.droppedVideoFrames};
  badWindows=count>=20&&dropped>=5&&dropped/count>=.12?badWindows+1:0;
  if(badWindows>=2&&(!branchStarted||current.currentTime<2.9)){
    badWindows=0;lowerTier(current,branchStarted?'selected':'idle',tiers.find(tier=>tier<activeTier));
  }
}
function tick(){
  cancelAnimationFrame(frame);
  if(disposed||completed||recoveringBranch)return;
  frames++;const t=branchFrameTime??movie.currentTime;
  if(!couponEmerging&&selected&&t>=1.23){
    couponEmerging=true;notify('coupon-emerging',{...detail(),mediaTime:t});
  }
  if(t!==lastTime){lastTime=t;lastAdvance=performance.now();}
  if(!document.hidden&&performance.now()-lastAdvance>2900){
    const lower=tiers.filter(value=>value<activeTier);movie.pause();startBranch(lower,t);return;
  }
  if(t>=3.55){
    reveal();
    if(!embedded){const phase=Math.max(0,Math.min(1,(t-3.55)/.84));surface.style.opacity=String(1-phase*phase*(3-2*phase));}
  }
  if(movie.ended||t>=4.775){finish();return;}
  frame=requestAnimationFrame(tick);
}
function play(){
  if(disposed||completed)return;
  if(!started){started=true;if(still)mediaFallback('static-request');else if(!idlePainted)playIdle();}
  offer();advance();
}
function desktopReady(){hostReady=true;advance();}
function dispose(){
  if(disposed)return;disposed=true;idleGeneration++;cancelAnimationFrame(frame);clearTimeout(fadeTimer);clearInterval(idleWatch);
  for(const id of timers)clearTimeout(id);timers.clear();buttons.hidden=true;
  for(const media of [idle,movie]){media.pause();media.removeAttribute('src');media.load();}
  if(tierCandidate){removeMedia(tierCandidate);tierCandidate=null;}
  removeEventListener('message',receive);
}
function receive(event){
  if(event.source!==parent||event.origin!==location.origin||event.data?.source!=='tac9-suite-honey-host')return;
  switch(event.data.command){
    case 'begin':play();break;
    case 'desktop-ready':desktopReady();break;
    case 'gift-choice':choose(event.data.gift);break;
    case 'gift-skip':skip();break;
    case 'dispose':dispose();break;
  }
}
buttons.addEventListener('click',e=>{const b=e.target.closest('button');if(!b)return;b.hasAttribute('data-skip')?skip():choose(b.dataset.gift);});
addEventListener('message',receive);
surface.addEventListener('ended',e=>{if(e.target===movie&&!recoveringBranch&&branchStarted)finish();},true);
surface.addEventListener('error',e=>{
  if(e.target!==movie||recoveringBranch||!branchStarted||disposed||completed)return;
  if(revealing)finish();else startBranch(tiers.filter(v=>v<activeTier),lastTime);
},true);
const idleWatch=setInterval(()=>{
  checkPacing(performance.now());
  if(disposed||completed||failed||document.hidden||branchStarted||revealing||!idlePainted||!started){previousSample=null;return;}
  const now=performance.now(),time=idle.currentTime;
  // Count moving video on screen. Decoder startup, tab suspension and a seek
  // during a quality change must not consume the Christmas opening.
  if(previousSample&&previousSample.media===idle&&!idle.paused){
    const elapsed=(now-previousSample.at)/1000;
    const delta=time-previousSample.time;
    if(elapsed<1&&delta>0)visibleMotion+=Math.min(elapsed,delta);
  }
  previousSample={media:idle,time,at:now};
  advance();
  if(branchStarted||revealing)return;
  if(time!==idleLastTime){
    if(time<idleLastTime-.5)idleCycles++;
    idleLastAdvance=now;idleLastTime=time;
  }else if(now-idleLastAdvance>2900){
    idlePainted=false;idle.pause();playIdle(tiers.filter(tier=>tier<activeTier));
  }
},200);
document.addEventListener('visibilitychange',()=>{previousSample=null;lastAdvance=idleLastAdvance=performance.now();});
window.TaC9HoneySplash={
  play,desktopReady,stop:dispose,choose,skip,pause(){idle.pause();movie.pause();},
  get state(){return {ready,firstFramePainted,playing:started&&!completed&&!failed,completed,failed,frames,time:movie.currentTime,idleTime:idle.currentTime,idleCycles,autoReplay:false,
    renderMode:staticMode?'christmas-still':'pre-rendered-'+activeTier+'p60',activeQuality:activeTier,hostReady,waitingForHost:!hostReady,
    giftChoicesReady:offered,selectedGift:selected,skipped,visibleOpeningSeconds:visibleMotion,mode:first?'first':'returning',spinMode:branchStarted?'selected-gift':'closed-presents',
    activePaused:branchStarted?movie.paused:idle.paused,couponEmerging,qualityChanges:qualityChanges.slice(),errors:[]};}
};
async function paintOpening(){
  for(const tier of tiers){
    const src=url('christmas-poster',tier,'jpg'),image=new Image();image.src=src;
    const decoded=await Promise.race([image.decode().then(()=>image.naturalWidth>0,()=>false),wait(1300).then(()=>false)]);
    if(disposed)return false;
    if(decoded){surface.style.backgroundImage='url("'+src+'")';return true;}
  }
  if(!still)await playIdle();
  return idlePainted;
}
if(await paintOpening()&&!disposed){
  await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
  if(!disposed){firstFramePainted=true;ready=true;notify('scene-ready',detail());}
  if(!embedded)play();else{offer();advance();}
}else if(!disposed)mediaFallback('first-frame-unavailable');
