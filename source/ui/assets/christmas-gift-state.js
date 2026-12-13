// The Suite keeps this origin and WebView profile across executable updates.
// Reserve the first presentation before showing choices, including on a static fallback.
(() => {
  'use strict';
  const key = 'tac9.christmasGift.2026.v1';
  const ids = ['claret', 'evergreen', 'tartan'];
  let firstPresentation = false, selectedThisLaunch = '';
  let stored;
  try { stored = JSON.parse(localStorage.getItem(key)); }
  catch { stored = {phase:'seen'}; }
  function write(phase, gift = '') {
    stored = {phase, gift};
    try { localStorage.setItem(key, JSON.stringify(stored)); return true; }
    catch { return false; }
  }
  window.TaC9GiftState = {
    get eligible() { return !stored; },
    get savedGift() { return ids.includes(stored?.gift) ? stored.gift : ''; },
    get selectedThisLaunch() { return selectedThisLaunch; },
    get claimed() { return stored?.phase === 'claimed'; },
    begin() {
      if (firstPresentation) return true;
      if (stored) return false;
      try {
        // Another Suite window may have presented the offer while this one loaded.
        const existing = localStorage.getItem(key);
        if (existing !== null) { stored = JSON.parse(existing) || {phase:'seen'}; return false; }
      } catch { return false; }
      firstPresentation = write('seen');
      if (firstPresentation) {
        // The server privately deals this PC's three slots. An offline opener can
        // still choose; submitting that pick creates the same board if needed.
        try {window.chrome?.webview?.postMessage(JSON.stringify({action:'christmasGiftPrepare'}));} catch {}
      }
      return firstPresentation;
    },
    select(id) {
      if (!firstPresentation || selectedThisLaunch || !ids.includes(id)) return false;
      selectedThisLaunch = id;
      write('picked', id);
      window.dispatchEvent(new Event('tac9:christmas-present-opened'));
      return true;
    },
    confirmSelection(id) {
      if (this.savedGift && this.savedGift !== id && ids.includes(id)) write(stored.phase, id);
    },
    claim() {
      if (!this.savedGift || this.claimed) return false;
      write('claimed', this.savedGift);
      return true;
    }
  };
})();
