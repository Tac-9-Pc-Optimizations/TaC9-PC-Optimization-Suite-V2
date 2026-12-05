(function (global) {
  'use strict';
  let claimed = false, mode = 'loading', presented = false, resolveReady;
  const ready = new Promise(resolve => { resolveReady = resolve; });
  let introStarted=false,resolveIntro,introTimeout;
  const introFinished=new Promise(resolve=>{resolveIntro=resolve;});
  const nextFrame = () => new Promise(resolve => requestAnimationFrame(resolve));
  const timeout = setTimeout(() => present('fallback'), 12000);

  function startIntro() {
    if(!presented || introStarted) return introFinished;
    introStarted=true;
    clearTimeout(introTimeout);
    const animation=mode==='ready'?global.tac9Spheres?.boot?.beginIntro():null;
    Promise.resolve(animation).then(()=>{
      const splash=document.getElementById('bootSplash');
      if(splash) splash.dataset.tac9Assembly='complete';
      resolveIntro({completedAt:performance.now()});
    });
    return introFinished;
  }

  async function present(nextMode) {
    if (claimed) return ready;
    claimed = true;
    clearTimeout(timeout);
    // Paint the final font metrics and the initialized camera together, never a partial splash.
    let fontTimeout;
    await Promise.race([
      Promise.allSettled([global.TaC9TitleText?.fontReady, document.fonts?.ready]),
      new Promise(resolve => { fontTimeout = setTimeout(resolve, 1500); })
    ]);
    clearTimeout(fontTimeout);
    await nextFrame();
    const splash = document.getElementById('bootSplash');
    mode = nextMode;
    if (splash) {
      splash.dataset.tac9Startup = mode;
      splash.setAttribute('aria-busy', 'false');
    }
    // The native host remains transparent through the HTML fade and its final compositor frames.
    await new Promise(resolve => setTimeout(resolve, 420));
    await nextFrame();
    await nextFrame();
    presented = true;
    if(global.chrome?.webview){
      global.chrome.webview.postMessage({ source: 'tac9-visual-preview', command: 'startup-ready' });
      introTimeout=setTimeout(startIntro,1200);
    }else startIntro();
    resolveReady({ mode, readyAt: performance.now() });
  }

  global.TaC9Splash = { ready, present, startIntro, introFinished, get mode() { return mode; }, get presented() { return presented; } };
})(window);
