// Only a choice or an explicit Skip consumes this round's first-run presentation.
(() => {
  'use strict';
  const key = 'tac9.christmasGift.2026.round2.pick';
  const ids = ['claret', 'evergreen', 'tartan'];
  let firstPresentation = false, selectedThisLaunch = '';
  let stored;
  function refresh() {
    try { stored = JSON.parse(localStorage.getItem(key)); }
    catch { /* An unreadable marker must not silently consume a present. */ }
  }
  function undecided() {
    return stored?.phase !== 'skipped' && !ids.includes(stored?.gift);
  }
  function write(phase, gift = '') {
    stored = {phase, gift};
    try { localStorage.setItem(key, JSON.stringify(stored)); } catch { /* Keep this session usable. */ }
  }
  refresh();
  window.TaC9GiftState = {
    get eligible() { return undecided(); },
    get savedGift() { return ids.includes(stored?.gift) ? stored.gift : ''; },
    get selectedThisLaunch() { return selectedThisLaunch; },
    get claimed() { return stored?.phase === 'claimed'; },
    get awaitingPresentation() { return stored?.phase === 'picked' && ids.includes(stored.gift); },
    acknowledgePresentation() {
      if (!this.awaitingPresentation) return;
      write('presented', this.savedGift);
    },
    begin() {
      refresh();
      if (!undecided()) return false;
      if (firstPresentation) return true;
      firstPresentation = true;
      // Preparing is idempotent. Closing here keeps the same board available next launch.
      try { window.chrome?.webview?.postMessage(JSON.stringify({action:'christmasGiftPrepare'})); } catch {}
      return true;
    },
    skip() {
      if (!firstPresentation || selectedThisLaunch) return false;
      refresh();
      if (!undecided()) return false;
      write('skipped');
      return true;
    },
    select(id) {
      if (!firstPresentation || selectedThisLaunch || !ids.includes(id)) return false;
      refresh();
      if (!undecided()) return false;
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
