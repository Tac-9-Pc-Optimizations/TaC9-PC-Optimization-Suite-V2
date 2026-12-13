(function (global) {
  'use strict';
  const splash = document.getElementById('bootSplash');
  const frame = document.getElementById('bootHoneyFrame');
  let resolveReady, resolveIntro, resolveFinish;
  let claimed = false, presented = false, started = false, runtimeReady = false, finished = false, failed = false;
  let handoff = null, workspacePainted = false, workspacePaintedAt = null, completing = false;
  let fadeFinished = Promise.resolve();
  const christmas = document.documentElement.dataset.tac9Theme === 'christmas';
  const gifts = global.TaC9GiftState;
  const choices = document.getElementById('christmasGiftChoices');
  const firstChristmas = christmas && Boolean(gifts?.eligible) && Boolean(choices);
  let decision = '', watchdog;
  const ready = new Promise(resolve => { resolveReady = resolve; });
  const introFinished = new Promise(resolve => { resolveIntro = resolve; });
  const animationFinished = new Promise(resolve => { resolveFinish = resolve; });
  const timeout = setTimeout(() => useFallback('startup-timeout'), 10000);
  const send = (command, fields = {}) => frame.contentWindow?.postMessage({ source: 'tac9-suite-honey-host', command, ...fields }, location.origin);

  let settleHome, ticket, giftAnchor, fallbackOpening;
  global.TaC9ChristmasHomeArrival = new Promise(resolve => { settleHome = resolve; });
  function finishHomeArrival() {
    if (ticket) { cancelAnimationFrame(ticket.frame); ticket.el.remove(); ticket=null; }
    if (!settleHome) return;
    const detail = firstChristmas && giftAnchor ? {selected:true,gift:decision} : {selected:false};
    const finish=settleHome; settleHome=null;
    finish(detail);
    global.dispatchEvent(new CustomEvent('tac9:christmas-home-arrival',{detail}));
  }
  global.addEventListener('pagehide',finishHomeArrival,{once:true});
  // Capture only the normalized mouth of the chosen present. Resize during a choice or film stays aligned.
  function locateGift(button) {
    const stage=choices.querySelector('.gift-stage').getBoundingClientRect(), box=button.getBoundingClientRect();
    return {x:(box.left+box.width*.5-stage.left)/stage.width,y:(box.top+box.height*.40-stage.top)/stage.height};
  }
  function liftTicket(gift) {
    if (!settleHome || !flight || !giftAnchor || decision !== gift || ticket || (failed && !fallbackOpening) || handoff) return;
    const el=document.createElement('div');
    el.className='santa-ticket-flight'; el.dataset.gift=gift; el.dataset.stage='lift'; el.setAttribute('aria-hidden','true'); el.inert=true;
    const envelope=document.createElement('div'); envelope.className='santa-ticket-envelope';
    const seal=document.createElement('i'); seal.className='santa-ticket-seal';
    envelope.append(seal); el.append(envelope); splash.append(el);
    ticket={el,frame:0,lifted:performance.now(),x:0,y:0,landedAt:null};
    moveTicket(ticket.lifted);
    returnChristmasFlight();
  }
  function moveTicket(now) {
    if (!ticket) return;
    const width=innerWidth, height=innerHeight;
    const unit=n=>Math.min(1,Math.max(0,n));
    const smooth=n=>n*n*(3-2*n);
    const mix=(a,b,t)=>a+(b-a)*t;
    let x,y,scale,roll,opacity=1;
    if (ticket.landedAt !== null) {
      // Santa vanishes down the center first. Its sealed ticket follows through the same opening.
      const t=unit((now-ticket.landedAt)/1780), ease=smooth(t);
      x=mix(ticket.fromX,.5,ease)*width; y=mix(ticket.fromY,.5,ease)*height;
      scale=mix(.82,.15,ease); roll=mix(-8,0,ease);
      opacity=1-smooth(unit((t-.89)/.11));
      if (t===1) { finishHomeArrival(); return; }
    } else {
      const sw=Math.min(width,height*16/9), sh=sw*9/16;
      const boxX=(width-sw)*.5+sw*giftAnchor.x, boxY=(height-sh)*.5+sh*giftAnchor.y;
      const t=unit((now-ticket.lifted)/1880), rise=smooth(unit(t/.36)), tow=smooth(unit((t-.31)/.69));
      const rect=flight.team.getBoundingClientRect();
      const turn=flight.phase==='back'?unit((flight.motion.currentTime||0)/3000):flight.phase==='away'?1:0;
      // Back plate starts broadside with the sleigh on the right; the hitch rolls into the middle in the stern plate.
      const tailX=rect.left+rect.width*mix(.88,.50,smooth(turn));
      const tailY=rect.top+rect.height*mix(.60,.82,smooth(turn));
      x=mix(boxX,tailX,tow); y=mix(boxY-sh*.16*rise,tailY,tow)-Math.sin(Math.PI*tow)*sh*.11;
      scale=mix(.16,1.04,rise)-.22*tow; roll=mix(-17,7,rise)-15*tow;
      opacity=unit(t/.07); if(tow>0)ticket.el.dataset.stage='tow';
    }
    ticket.x=x/width;ticket.y=y/height;
    ticket.el.style.transform='translate3d('+x+'px,'+y+'px,0) translate(-50%,-50%) rotate('+roll+'deg) scale('+scale+')';
    ticket.el.style.opacity=opacity;
    ticket.frame=requestAnimationFrame(moveTicket);
  }
  if (!christmas) finishHomeArrival();

  let flight;
  function setFlightPlate(name, loop) {
    const {video, team} = flight;
    team.dataset.angle = name;
    video.classList.remove('decoded');
    video.loop = loop;
    video.src = './honey-splash/christmas-sleigh-' + name + '.webm';
    video.play().catch(() => {}); // The matching photographed poster stays visible if decoding is unavailable.
  }
  function removeFlight() {
    if (!flight) return;
    const {layer, video, motion, arrived} = flight;
    flight = null;
    if (motion) { motion.onfinish = null; motion.cancel(); }
    video.pause();
    video.removeAttribute('src');
    video.load();
    layer.remove();
    arrived();
  }
  function startChristmasFlight() {
    if (!christmas || flight) return;
    const layer = document.createElement('div');
    layer.className = 'christmas-sleigh-flight';
    layer.setAttribute('aria-hidden', 'true');
    layer.inert = true;
    layer.innerHTML = '<div class="sleigh-path"><div class="sleigh-team"><video muted playsinline disablepictureinpicture></video></div></div>';
    const carrier = layer.firstElementChild, team = carrier.firstElementChild, video = team.firstElementChild;
    video.muted = true;
    video.addEventListener('playing', () => video.classList.add('decoded'));
    video.addEventListener('error', () => video.classList.remove('decoded'));
    // The same team passes behind gift controls before it flies over the real workspace.
    splash.append(layer);
    let arrived;
    const arrival = new Promise(resolve => { arrived = resolve; });
    flight = {layer,carrier,team,video,arrived,arrival,phase:'out',motion:null};
    layer.dataset.flightPhase = 'out';
    setFlightPlate('out',true);
    flight.motion = carrier.animate([
      {transform:'translate(-39vw,39vh) scale(.77) rotate(-5deg)',offset:0},
      {transform:'translate(3vw,32vh) scale(.92) rotate(-4deg)',offset:.24},
      {transform:'translate(45vw,24vh) scale(1.04) rotate(-1deg)',offset:.50},
      {transform:'translate(90vw,24vh) scale(.96) rotate(2deg)',offset:.74},
      {transform:'translate(139vw,18vh) scale(.84) rotate(-2deg)',offset:1}
    ], {duration:4150, fill:'forwards', easing:'linear'});
    flight.motion.onfinish = () => {
      if (!flight || flight.phase !== 'out') return;
      flight.phase = 'offscreen';layer.dataset.flightPhase = 'offscreen';
      video.pause();
      // Leave clear air between the exit and reentry, including after an immediate gift pick.
      flight.turnAt = performance.now() + 260;
      setTimeout(returnChristmasFlight,260);
    };
  }
  function returnChristmasFlight() {
    if (!flight || flight.phase !== 'offscreen' || performance.now()+5 < flight.turnAt ||
        !workspacePainted || (firstChristmas && !decision) || (firstChristmas && decision !== 'skip' && !ticket)) return;
    flight.phase = 'back';
    flight.layer.dataset.flightPhase = 'back';
    setFlightPlate('back',false);
    const carrier = flight.carrier;
    flight.motion.cancel();
    flight.motion = carrier.animate([
      {transform:'translate(139vw,18vh) scale(.88) rotate(2deg)',offset:0},
      {transform:'translate(109vw,21vh) scale(.98) rotate(1deg)',offset:.2},
      {transform:'translate(78vw,26vh) scale(1.06) rotate(-2deg)',offset:.48},
      {transform:'translate(58vw,33vh) scale(1.03) rotate(-3deg)',offset:.73},
      {transform:'translate(50vw,42vh) scale(.96) rotate(0deg)',offset:1}
    ], {duration:3000,fill:'forwards',easing:'cubic-bezier(.22,.3,.38,1)'});
    flight.motion.onfinish = () => {
      if (!flight || flight.phase !== 'back') return;
      flight.phase = 'away';flight.layer.dataset.flightPhase = 'away';
      setFlightPlate('away',true);
      flight.arrived();
    };
  }
  function landChristmasFlight() {
    if (!flight || (failed && !ticket) || decision === 'skip' || flight.phase !== 'away') { finishHomeArrival(); removeFlight(); return; }
    const {layer,carrier,motion} = flight;
    flight.phase='landing';layer.dataset.flightPhase='landing';
    const current = getComputedStyle(carrier).transform;
    document.body.append(layer);
    if (ticket) {
      document.body.append(ticket.el); ticket.el.dataset.stage='landing';
      ticket.fromX=ticket.x;ticket.fromY=ticket.y;ticket.landedAt=performance.now();
    }
    motion.onfinish=null;motion.cancel();
    flight.motion=carrier.animate([
      {transform:current,opacity:1,offset:0},
      {transform:'translate(50vw,46.2vh) scale(.59)',opacity:1,offset:.40},
      {transform:'translate(50vw,49.5vh) scale(.13)',opacity:.95,offset:.84},
      {transform:'translate(50vw,50vh) scale(.01)',opacity:0,offset:1}
    ], {duration:1350,fill:'forwards',easing:'cubic-bezier(.32,0,.6,1)'});
    flight.motion.onfinish=()=>{removeFlight();if(!ticket)finishHomeArrival();};
  }
  global.addEventListener('tac9:workspace-reveal', landChristmasFlight, {once:true});

  let invitation;
  function stopInvitation() {
    if (!invitation) return;
    const {audio,caption,controller,timer} = invitation;
    invitation = null;
    controller.abort();
    clearInterval(timer);
    audio.pause();
    audio.removeAttribute('src');
    audio.load();
    audio.remove();
    caption.remove();
  }
  async function playInvitation() {
    if (invitation || !firstChristmas || decision) return;
    const caption = document.createElement('div');
    caption.className = 'santa-invitation';
    caption.setAttribute('role','status');
    caption.setAttribute('aria-live','polite');
    const speaker = document.createElement('b');
    speaker.textContent = 'Santa';
    const words = document.createElement('span');
    words.textContent = 'Pick your present!';
    caption.append(speaker,words);
    choices.querySelector('.gift-stage').append(caption);
    const audio = document.createElement('audio');
    audio.dataset.santaInvitation = '';
    audio.preload = 'auto';
    audio.src = './honey-splash/christmas-santa-invitation.wav';
    choices.append(audio);
    const controller = new AbortController();
    const current = invitation = {audio,caption,controller,timer:null};
    try {
      const response = await fetch('./honey-splash/christmas-santa-invitation.json',{signal:controller.signal});
      if (!response.ok) throw new Error('Missing invitation cues');
      const {cues,duration} = await response.json();
      if (current !== invitation) return;
      let fallbackAt = null;
      const start = performance.now();
      const captionOnly = () => {
        if (current !== invitation || fallbackAt !== null) return;
        fallbackAt = performance.now() - audio.currentTime*1000;
        audio.pause();
      };
      audio.addEventListener('error',captionOnly,{once:true});
      const tick = () => {
        if (current !== invitation) return;
        if (!audio.currentTime && performance.now()-start > 1800) captionOnly();
        const t = fallbackAt === null ? audio.currentTime : (performance.now()-fallbackAt)/1000;
        if (t >= duration || audio.ended) { stopInvitation(); return; }
        const cue = cues.find(cue => t >= cue.start && t < cue.end);
        caption.hidden = !cue;
        if (cue && words.textContent !== cue.text) words.textContent = cue.text;
      };
      current.timer = setInterval(tick,50);
      tick();
      audio.play().then(()=>{if(current!==invitation || fallbackAt!==null) audio.pause();},captionOnly);
    } catch {
      if (current === invitation) words.textContent = 'Pick your present! One might have a free optimization in it. Good luck!';
    }
  }
  global.addEventListener('pagehide',stopInvitation,{once:true});

  function watchHandoff() {
    clearTimeout(watchdog);
    if (!failed && runtimeReady && workspacePainted && (!firstChristmas || decision || choices.hidden))
      watchdog = setTimeout(() => useFallback('handoff-timeout'), 14500);
  }
  function decide(gift) {
    if (!firstChristmas || decision) return;
    if (gift && !gifts.select(gift)) return;
    decision = gift || 'skip';
    if (gift) {
      const button=choices.querySelector('[data-gift-choice="'+gift+'"]');
      if(button) giftAnchor=locateGift(button);
    }
    stopInvitation();
    choices.hidden = true;
    returnChristmasFlight();
    delete splash.dataset.choosingGift;
    if (gift) splash.dataset.openingGift = gift;
    if (failed) {
      if (runtimeReady && workspacePainted) complete();
    } else {
      send(gift ? 'gift-choice' : 'gift-skip', gift ? {gift} : {});
      watchHandoff();
    }
  }
  function offerChoices() {
    if (!firstChristmas || decision || !choices.hidden) return;
    if (!gifts.begin()) { decide(''); return; }
    document.querySelector('.app').inert = true;
    choices.hidden = false;
    playInvitation();
    splash.dataset.choosingGift = 'true';
    clearTimeout(watchdog);
    choices.querySelector('[data-gift-choice]')?.focus({preventScroll:true});
  }
  choices?.addEventListener('click', event => {
    const button = event.target.closest('button');
    if (button?.hasAttribute('data-gift-choice')) decide(button.dataset.giftChoice);
    else if (button?.hasAttribute('data-gift-skip')) { gifts.skip(); decide(''); }
  });
  choices?.addEventListener('keydown', event => {
    if (event.key === 'Escape') { event.preventDefault(); gifts.skip(); decide(''); }
  });

  // The fallback uses the same chosen-only lid poses as the MP4. It works even when the movie decoder fails.
  function openFallbackGift() {
    if (fallbackOpening || !giftAnchor || ticket || handoff) return fallbackOpening;
    const plate = document.createElement('img');
    plate.className = 'christmas-fallback-opening';
    plate.alt = '';
    plate.dataset.gift = decision;
    const loaded = new Promise(resolve => {
      plate.onload = () => resolve(true);
      plate.onerror = () => resolve(false);
      setTimeout(() => resolve(false), 1200);
    });
    plate.src = './honey-splash/christmas-open-' + decision + '.webp';
    splash.querySelector('.honey-static-fallback').append(plate);
    fallbackOpening = (async () => {
      if (await loaded) await new Promise(resolve => setTimeout(resolve, 850));
      else plate.remove();
      if (!flight) startChristmasFlight();
      liftTicket(decision);
    })();
    return fallbackOpening;
  }
  function useFallback(reason) {
    if (finished || failed) return;
    // The customer can spend as long as needed making a first-run choice. The
    // per-decision watchdog starts when they pick and the workspace is ready.
    if (reason === 'native-renderer-recovery' && firstChristmas && presented && (!choices.hidden || decision)) return;
    failed = true;
    // Once the live workspace is visible, a decoder failure should simply clear the glass.
    if (handoff) { if (!christmas) send('dispose'); complete(); return; }
    splash.dataset.tac9Startup = 'fallback';
    splash.dataset.honeyFallback = reason;
    send('dispose');
    frame.src = 'about:blank';
    if (!presented) notifyPresented('fallback');
    if (firstChristmas && !decision) offerChoices();
    else if (runtimeReady && workspacePainted) complete();
  }

  function startIntro() {
    if (!presented || started) return introFinished;
    started = true;
    startChristmasFlight();
    splash.dataset.tac9Assembly = 'assembling';
    if (!failed) send('begin');
    resolveIntro({ completedAt: performance.now() });
    return introFinished;
  }
  async function present(mode) {
    if (claimed) return ready;
    claimed = true;
    failed = mode === 'fallback';
    splash.dataset.tac9Startup = mode;
    splash.setAttribute('aria-busy', 'false');
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    notifyPresented(mode);
    return ready;
  }
  function notifyPresented(mode) {
    if (presented) return;
    clearTimeout(timeout);
    claimed = true;
    splash.dataset.tac9Startup = mode;
    splash.setAttribute('aria-busy', 'false');
    presented = true;
    resolveReady({ mode, readyAt: performance.now() });
    if (global.chrome?.webview) global.chrome.webview.postMessage(JSON.stringify({ action: 'splashReady' }));
    else startIntro();
  }
  function beginReveal() {
    if (!runtimeReady || !workspacePainted || handoff) return;
    if (flight && (!failed || ticket) && decision !== 'skip' && flight.phase !== 'away') {
      const team = flight;
      returnChristmasFlight();
      if (!team.revealPending) {
        team.revealPending = Promise.race([team.arrival, new Promise(resolve => setTimeout(resolve, 7800))]).then(() => {
          if (flight === team && team.phase !== 'away') removeFlight();
          return beginReveal();
        });
      }
      return team.revealPending;
    }
    handoff = performance.now();
    document.querySelector('.app').inert = false;
    global.dispatchEvent(new CustomEvent('tac9:workspace-reveal'));
    document.body.classList.remove('booting');
    document.body.classList.add('tac9-revealed');
    document.body.dataset.tac9Reveal = 'expanding';
    if (failed || christmas) {
      const duration = failed ? 850 : decision && decision !== 'skip' ? 840 : 480;
      if (christmas) splash.style.setProperty('--christmas-handoff-duration', duration + 'ms');
      fadeFinished = new Promise(resolve => {
        let guard;
        const finishFade = () => { clearTimeout(guard); splash.removeEventListener('transitionend', end); resolve(); };
        const end = event => { if (event.target === splash && event.propertyName === 'opacity') finishFade(); };
        splash.addEventListener('transitionend', end);
        guard = setTimeout(finishFade, duration + 160);
      });
    }
    splash.classList.add('honey-finishing', 'honey-crossfade');
  }
  async function complete() {
    if (finished || completing || !runtimeReady || !workspacePainted) return;
    if (firstChristmas && !decision) return;
    clearTimeout(watchdog);
    completing = true;
    if (failed && firstChristmas && decision !== 'skip') await openFallbackGift();
    await beginReveal();
    await fadeFinished;
    finished = true;
    resolveFinish();
  }
  async function paintWorkspace() {
    const app = document.querySelector('.app');
    app.inert = true;
    document.body.classList.add('honey-workspace-ready');
    await Promise.race([document.fonts.ready, new Promise(resolve => setTimeout(resolve, 1000))]);
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    workspacePainted = true;
    returnChristmasFlight();
    workspacePaintedAt = performance.now();
  }
  async function revealSuite() {
    runtimeReady = true;
    await ready;
    // The native host starts the movie once the painted window is visible.
    if (global.chrome?.webview) await introFinished;
    else await startIntro();
    await paintWorkspace();
    if (failed) {
      if (firstChristmas && !decision) offerChoices();
      else await complete();
    } else {
      send('desktop-ready');
      watchHandoff();
    }
    return animationFinished;
  }
  function onMessage(event) {
    if (event.origin !== location.origin || event.source !== frame.contentWindow || event.data?.source !== 'tac9-honey-globe') return;
    switch (event.data.command) {
      case 'scene-ready': present('ready'); break;
      case 'fallback-ready': useFallback('media-unavailable-or-stalled'); break;
      case 'gift-choices-ready': offerChoices(); break;
      case 'coupon-emerging': liftTicket(event.data.gift); break;
      case 'reveal-start': if (!failed && (!firstChristmas || decision)) beginReveal(); break;
      case 'handoff-complete': complete(); break;
    }
  }
  global.addEventListener('message', onMessage);
  global.TaC9Splash = {
    ready, introFinished, present, startIntro, revealSuite, useFallback,
    get mode() { return failed ? 'fallback' : 'ready'; },
    get presented() { return presented; },
    get state() { return { presented, started, runtimeReady, finished, failed, handoff, workspacePainted, workspacePaintedAt, sequence: 'single-honey-playback', transition: 'painted-workspace-crossfade' }; },
    dispose() { stopInvitation(); if (!handoff) {finishHomeArrival();removeFlight();} clearTimeout(timeout); clearTimeout(watchdog); send('dispose'); global.removeEventListener('message', onMessage); }
  };
  if (new URLSearchParams(location.search).has('safeSplash')) useFallback('safe-startup');
  else {
    const url = new URL(frame.dataset.src, location.href);
    if (christmas) url.searchParams.set('giftMode', firstChristmas ? 'first' : 'returning');
    frame.src = url.href;
  }
})(window);
