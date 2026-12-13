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

  function watchHandoff() {
    clearTimeout(watchdog);
    if (!failed && runtimeReady && workspacePainted && (!firstChristmas || decision || choices.hidden))
      watchdog = setTimeout(() => useFallback('handoff-timeout'), 14500);
  }
  function decide(gift) {
    if (!firstChristmas || decision) return;
    if (gift && !gifts.select(gift)) return;
    decision = gift || 'skip';
    choices.hidden = true;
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
    splash.dataset.choosingGift = 'true';
    clearTimeout(watchdog);
    choices.querySelector('[data-gift-choice]')?.focus({preventScroll:true});
  }
  choices?.addEventListener('click', event => {
    const button = event.target.closest('button');
    if (button?.hasAttribute('data-gift-choice')) decide(button.dataset.giftChoice);
    else if (button?.hasAttribute('data-gift-skip')) decide('');
  });
  choices?.addEventListener('keydown', event => {
    if (event.key === 'Escape') { event.preventDefault(); decide(''); }
  });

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
    beginReveal();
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
    workspacePaintedAt = performance.now();
  }
  async function revealSuite() {
    runtimeReady = true;
    await ready;
    await startIntro();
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
      case 'reveal-start': if (!firstChristmas || decision) beginReveal(); break;
      case 'handoff-complete': complete(); break;
    }
  }
  global.addEventListener('message', onMessage);
  global.TaC9Splash = {
    ready, introFinished, present, startIntro, revealSuite, useFallback,
    get mode() { return failed ? 'fallback' : 'ready'; },
    get presented() { return presented; },
    get state() { return { presented, started, runtimeReady, finished, failed, handoff, workspacePainted, workspacePaintedAt, sequence: 'single-honey-playback', transition: 'painted-workspace-crossfade' }; },
    dispose() { clearTimeout(timeout); clearTimeout(watchdog); send('dispose'); global.removeEventListener('message', onMessage); }
  };
  if (new URLSearchParams(location.search).has('safeSplash')) useFallback('safe-startup');
  else {
    const url = new URL(frame.dataset.src, location.href);
    if (christmas) url.searchParams.set('giftMode', firstChristmas ? 'first' : 'returning');
    frame.src = url.href;
  }
})(window);
