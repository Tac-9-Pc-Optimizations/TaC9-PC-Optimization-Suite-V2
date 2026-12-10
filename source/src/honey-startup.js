(function (global) {
  'use strict';
  const splash = document.getElementById('bootSplash');
  const frame = document.getElementById('bootHoneyFrame');
  let resolveReady, resolveIntro, resolveFinish;
  let claimed = false, presented = false, started = false, runtimeReady = false, finished = false, failed = false;
  let handoff = null, workspacePainted = false, workspacePaintedAt = null, completing = false;
  let fadeFinished = Promise.resolve();
  const ready = new Promise(resolve => { resolveReady = resolve; });
  const introFinished = new Promise(resolve => { resolveIntro = resolve; });
  const animationFinished = new Promise(resolve => { resolveFinish = resolve; });
  const timeout = setTimeout(() => useFallback('startup-timeout'), 10000);
  const send = command => frame.contentWindow?.postMessage({ source: 'tac9-suite-honey-host', command }, location.origin);

  function useFallback(reason) {
    if (finished || failed) return;
    failed = true;
    // Once the live workspace is visible, a decoder failure should simply clear the glass.
    if (handoff) { send('dispose'); complete(); return; }
    splash.dataset.tac9Startup = 'fallback';
    splash.dataset.honeyFallback = reason;
    send('dispose');
    frame.src = 'about:blank';
    if (!presented) notifyPresented('fallback');
    if (runtimeReady && workspacePainted) complete();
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
    document.body.classList.remove('booting');
    document.body.classList.add('tac9-revealed');
    document.body.dataset.tac9Reveal = 'expanding';
    if (failed) fadeFinished = new Promise(resolve => {
      const end = event => { if (event.target === splash && event.propertyName === 'opacity') { splash.removeEventListener('transitionend', end); resolve(); } };
      splash.addEventListener('transitionend', end);
      setTimeout(() => { splash.removeEventListener('transitionend', end); resolve(); }, 1000);
    });
    splash.classList.add('honey-finishing', 'honey-crossfade');
  }
  async function complete() {
    if (finished || completing || !runtimeReady || !workspacePainted) return;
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
      beginReveal();
      await complete();
    } else {
      send('desktop-ready');
      // A stalled renderer must not keep a prepared native workspace covered forever.
      const watchdog = setTimeout(() => useFallback('handoff-timeout'), 14500);
      await animationFinished;
      clearTimeout(watchdog);
    }
    return animationFinished;
  }
  function onMessage(event) {
    if (event.origin !== location.origin || event.source !== frame.contentWindow || event.data?.source !== 'tac9-honey-globe') return;
    switch (event.data.command) {
      case 'scene-ready': present('ready'); break;
      case 'fallback-ready': useFallback('media-unavailable-or-stalled'); break;
      case 'reveal-start': beginReveal(); break;
      case 'handoff-complete': complete(); break;
    }
  }
  global.addEventListener('message', onMessage);
  global.TaC9Splash = {
    ready, introFinished, present, startIntro, revealSuite, useFallback,
    get mode() { return failed ? 'fallback' : 'ready'; },
    get presented() { return presented; },
    get state() { return { presented, started, runtimeReady, finished, failed, handoff, workspacePainted, workspacePaintedAt, sequence: 'single-honey-playback', transition: 'painted-workspace-crossfade' }; },
    dispose() { clearTimeout(timeout); send('dispose'); global.removeEventListener('message', onMessage); }
  };
  if (new URLSearchParams(location.search).has('safeSplash')) useFallback('safe-startup');
})(window);
