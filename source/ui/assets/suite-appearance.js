(() => {
  'use strict';
  const key = 'tac9.suite.appearance.v1';
  const root = document.documentElement;
  const valid = value => ['classic', 'christmas', 'auto'].includes(value);
  function readMode() {
    try {
      const value = localStorage.getItem(key);
      if (valid(value)) return value;
    } catch { /* Appearance is still usable for this session. */ }
    return 'auto';
  }
  let mode = readMode();
  let rollover;
  function refresh() {
    const now = new Date();
    const theme = mode === 'auto' ? (now.getMonth() === 11 ? 'christmas' : 'classic') : mode;
    const changed = root.dataset.tac9Theme !== theme;
    root.dataset.tac9Theme = theme;
    const selector = document.getElementById('suiteAppearance');
    if (selector) selector.value = mode;
    const icon = document.querySelector('link[rel="icon"][data-christmas]');
    if (icon) {
      const href = theme === 'christmas' ? icon.dataset.christmas : icon.dataset.classic;
      if (icon.getAttribute('href') !== href) icon.setAttribute('href', href);
      icon.type = theme === 'christmas' ? 'image/webp' : 'image/png';
    }
    root.toggleAttribute('data-tac9-hidden', document.hidden);
    clearTimeout(rollover);
    if (mode === 'auto' && !document.hidden) {
      const tomorrow = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
      rollover = setTimeout(refresh, tomorrow.getTime() - now.getTime() + 100);
    }
    if (changed) {
      window.dispatchEvent(new CustomEvent('tac9:appearancechange', {detail: {theme}}));
      if (window === window.top) window.chrome?.webview?.postMessage(JSON.stringify({action:'windowAppearance', theme}));
    }
  }
  function setMode(value) {
    if (!valid(value)) return;
    mode = value;
    try { localStorage.setItem(key, mode); } catch { /* Use the in-memory choice. */ }
    refresh();
    const health = document.getElementById('healthCenterFrame');
    if (health && health.contentWindow) health.contentWindow.postMessage({source:'tac9-appearance', mode}, location.origin);
  }
  refresh();
  window.addEventListener('storage', event => {
    if (event.key === key || event.key === null) { mode = readMode(); refresh(); }
  });
  window.addEventListener('message', event => {
    if (window !== window.parent && event.source === window.parent && event.origin === location.origin &&
        event.data?.source === 'tac9-appearance' && valid(event.data.mode)) {
      mode = event.data.mode;
      refresh();
    }
  });
  document.addEventListener('visibilitychange', refresh);
  window.addEventListener('pageshow', refresh);
  document.addEventListener('DOMContentLoaded', () => {
    refresh();
    const selector = document.getElementById('suiteAppearance');
    selector?.addEventListener('change', () => setMode(selector.value));
    const health = document.getElementById('healthCenterFrame');
    health?.addEventListener('load', () => health.contentWindow?.postMessage({source:'tac9-appearance', mode}, location.origin));
  }, {once: true});
})();
