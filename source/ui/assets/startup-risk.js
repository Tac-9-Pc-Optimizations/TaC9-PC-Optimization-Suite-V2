(() => {
  'use strict';
  const dialog = document.getElementById('startupRiskDialog');
  const check = document.getElementById('startupRiskConfirm');
  const proceed = document.getElementById('startupRiskContinue');
  const exit = document.getElementById('startupRiskExit');
  const error = document.getElementById('startupRiskError');
  let phase = 'initial', send, timer, splashObserver;
  function display() {
    if (phase !== 'waiting' || document.getElementById('bootSplash')) return;
    splashObserver?.disconnect();
    phase = 'review';
    check.checked = false;
    proceed.disabled = true;
    dialog.showModal();
    check.focus({preventScroll:true});
    dialog.scrollTop = 0;
  }
  function fail(message) {
    clearTimeout(timer);
    phase = 'review';
    error.textContent = message || 'The Suite could not confirm your choice. Try again or exit.';
    error.hidden = false;
    check.disabled = false;
    proceed.disabled = !check.checked;
  }
  check.addEventListener('change', () => { proceed.disabled = phase !== 'review' || !check.checked; });
  dialog.addEventListener('cancel', event => event.preventDefault());
  window.addEventListener('keydown', event => {
    if (dialog.open && event.key === 'Escape') { event.preventDefault(); event.stopImmediatePropagation(); }
  },true);
  exit.addEventListener('click', () => send({ action:'window', command:'close' }));
  proceed.addEventListener('click', () => {
    if (phase !== 'review' || !check.checked || !dialog.open) return;
    phase = 'sending';
    proceed.disabled = check.disabled = true;
    error.hidden = true;
    timer = setTimeout(() => fail(), 10000);
    try {
      if (!send({ action:'acceptStartupRisk', confirmed:true })) fail();
    } catch { fail(); }
  });
  window.addEventListener('tac9-startup-complete', display, true);
  window.TaC9StartupRisk = {
    receive(message, postNative) {
      if (message.type === 'mode' && message.startupRiskRequired === true && phase === 'initial') {
        phase = 'waiting';
        send = postNative;
        document.body.setAttribute('data-risk-pending','');
        const splash = document.getElementById('bootSplash');
        if (splash) {
          // Covers the fallback launch path even if no animation-complete event is sent.
          splashObserver = new MutationObserver(display);
          splashObserver.observe(splash.parentNode, {childList:true});
        } else display();
      }
      if (message.type !== 'startupRiskAccepted') return false;
      if (phase !== 'sending') return true;
      if (message.success !== true) { fail(message.message); return true; }
      clearTimeout(timer);
      phase = 'accepted';
      dialog.close();
      document.body.removeAttribute('data-risk-pending');
      window.dispatchEvent(new CustomEvent('tac9-risk-accepted'));
      return true;
    }
  };
})();
