(() => {
  'use strict';
  const gift = document.getElementById('christmasGift');
  const ticket = gift.querySelector('.gift-ticket');
  const dismiss = gift.querySelector('[data-gift-dismiss]');
  const bell = document.getElementById('notificationsButton');
  const homeButton = document.getElementById('homeChristmasTicket');
  const homeStatus = document.getElementById('homeChristmasTicketStatus');
  let returnFocus;
  const copy = gift.querySelector('[data-gift-copy]');
  const code = gift.querySelector('.gift-code code');
  const state = window.TaC9GiftState;
  const claimButton = gift.querySelector('[data-gift-claim]');
  const redemption = gift.querySelector('.gift-redemption');
  const heading = gift.querySelector('#christmasGiftTitle');
  const instructions = gift.querySelector('#christmasGiftInstructions');
  const drawStatus = gift.querySelector('[data-gift-draw-status]');
  const retry = gift.querySelector('[data-gift-draw-retry]');
  const fileNote = gift.querySelector('[data-gift-file]');
  const stamp = gift.querySelector('[data-gift-code-overlay]');
  let smokeFixture = false;
  const display = text => window.TaC9I18n?.t(text) || text;
  const isChristmas = () => document.documentElement.dataset.tac9Theme === 'christmas';
  const riskPending = () => document.body.hasAttribute('data-risk-pending');
  let ready = false;
  let dismissedThisLaunch = false;
  let failureReason = '';
  let arrived = false, arrivalPromise;
  let drawRequested = false, drawPending = false, drawFailed = false, drawTimer;
  let result, recoveredExistingTicket = false;

  function validResult(data) {
    if (data?.campaign !== 'christmas-2026-round-2' || !['claret','evergreen','tartan'].includes(data.gift) ||
        typeof data.redeemed !== 'boolean' || typeof data.claimCode !== 'string') return false;
    return data.prize === 'discount' ? /^TAC9-R2-50-[A-F0-9]{32}$/.test(data.claimCode) :
      data.prize === 'free-opti' && /^TAC9-R2-WIN-[A-F0-9]{32}$/.test(data.claimCode);
  }

  function onHomeScreen() {
    const current = document.querySelector('.nav-button.active[data-view]')?.dataset.view;
    return !current || current === 'home';
  }
  function acknowledgeVisibleAward() {
    requestAnimationFrame(() => {
      if (!riskPending() && state?.awaitingPresentation && !gift.hidden && gift.getClientRects().length && (result || smokeFixture) &&
          isChristmas() && onHomeScreen() && ready && arrived && !document.getElementById('bootSplash') &&
          document.visibilityState === 'visible') state.acknowledgePresentation();
    });
  }
  function loadTicket() {
    if (!isChristmas()) return;
    const winner = result?.prize === 'free-opti';
    const confirmed = Boolean(result || smokeFixture);
    const onHome = !riskPending() && ready && arrived && !document.getElementById('bootSplash');
    if (homeButton) {
      homeButton.hidden = !(onHome && state.savedGift);
      homeButton.setAttribute('aria-expanded', String(!gift.hidden));
    }
    const art = confirmed && onHome ? (winner ? './assets/christmas-free-opti.webp' : './assets/christmas-discount.webp') : ticket.dataset.src;
    if (ticket.getAttribute('src') !== art) ticket.setAttribute('src', art);
    heading.textContent = display(!confirmed ? 'Your Christmas present' :
      winner ? 'You won a free TaC9 OS Level 3 Opti!' : 'You won $50 off TaC9 OS Level 3 Opti!');
    const redemptionInstructions = result?.redeemed ? 'This ticket has already been redeemed.' : 'Open a private TaC9 Discord ticket and include your code.';
    instructions.textContent = (confirmed && recoveredExistingTicket ? display('This PC already opened a different present. This is its original ticket.') + ' ' : '') + display(redemptionInstructions);
    const visibleCode = onHome ? (result?.claimCode || (smokeFixture ? 'QA SAMPLE - NOT REDEEMABLE' : '')) : '';
    code.textContent = visibleCode;
    stamp.textContent = visibleCode;
    stamp.hidden = !visibleCode || !onHome;
    claimButton.disabled = !confirmed;
    claimButton.hidden = !confirmed || state.claimed;
    redemption.hidden = !confirmed || !state.claimed;
    copy.disabled = !result;
    fileNote.hidden = !winner;
    if (winner) fileNote.textContent = result.winnerFile ?
      display('Winner file') + ' · ' + result.winnerFile :
      display('Retry the prize check to save Winner Free Opti.txt in your TaC9 Opti Folder.');
    const message = drawFailed ? failureReason :
      !confirmed ? (drawPending ? 'Checking your saved present…' : 'Your present is saved. A live prize check is required for your personal code.') : '';
    if (homeStatus) {
      homeStatus.hidden = !(onHome && state.savedGift && message);
      homeStatus.textContent = display(message);
    }
    drawStatus.textContent = display(message);
    drawStatus.hidden = !message;
    retry.hidden = drawPending || !(drawFailed || (winner && !result.winnerFile));
    if (confirmed && !gift.hidden) acknowledgeVisibleAward();
  }

  function drawEnded(data) {
    if (data?.type !== 'christmasGiftDraw' || !drawRequested || !state?.savedGift) return;
    clearTimeout(drawTimer);
    drawPending = false;
    if (data.status === 'ok' && validResult(data)) {
      if (data.gift !== state.savedGift) recoveredExistingTicket = true;
      state.confirmSelection(data.gift);
      result = {campaign:data.campaign, gift:data.gift, prize:data.prize, claimCode:data.claimCode, redeemed:data.redeemed,
        winnerFile:typeof data.winnerFile === 'string' ? data.winnerFile : ''};
      smokeFixture = false;
      drawFailed = false;
    } else {
      result = undefined;
      smokeFixture = data.status === 'smoke';
      drawFailed = !smokeFixture && data.status !== 'preview';
      const reasons = {
        busy:'Your present is saved. Too many ticket checks arrived together. Wait a minute, then retry.',
        identity:'Your present is saved. Windows could not identify this PC. Open the Suite again and retry.',
        service:'Your present is saved. The Christmas ticket service is unavailable. Retry later.',
        verification:'Your present is saved. The Suite could not verify the ticket response. Retry this same present.',
        timeout:'Your present is saved. The ticket service took too long to reply. Retry this same present.',
        connection:'Your present is saved. Check your internet connection, then retry this same present.'
      };
      failureReason = reasons[data.reason] || reasons[data.status] || 'Your present is saved. The Suite could not verify it with the ticket service. Open your ticket and retry.';

    }
    loadTicket();
    showNewTicket();
    window.dispatchEvent(new Event('tac9:christmas-ticket-changed'));
  }
  function checkDraw() {
    if (riskPending() || drawRequested || !state?.savedGift || !isChristmas() || !window.chrome?.webview?.postMessage) return;
    drawRequested = true; drawPending = true; drawFailed = false;
    drawTimer = setTimeout(() => drawEnded({type:'christmasGiftDraw',status:'timeout'}), 20000);
    try {window.chrome.webview.postMessage(JSON.stringify({action:'christmasGiftDraw',gift:state.savedGift}));}
    catch {drawEnded({type:'christmasGiftDraw',status:'unavailable'});}
  }
  window.chrome?.webview?.addEventListener('message', event => drawEnded(event.data));
  window.addEventListener('tac9:christmas-present-opened', checkDraw);
  retry.addEventListener('click', () => { if (!drawPending) {drawRequested = false; checkDraw(); loadTicket();} });
  function close() {
    if (gift.hidden) return;
    dismissedThisLaunch = true;
    if (gift.contains(document.activeElement)) (returnFocus?.isConnected && !returnFocus.hidden ? returnFocus : bell)?.focus({preventScroll: true});
    returnFocus = undefined;
    gift.hidden = true;
    window.dispatchEvent(new Event('tac9:christmas-ticket-changed'));
    homeButton?.setAttribute('aria-expanded', 'false');
    bell?.setAttribute('aria-expanded', 'false');
  }
  function open(moveFocus = true) {
    if (riskPending() || !isChristmas() || !ready || !state?.savedGift || document.getElementById('bootSplash') || !arrived) return false;
    checkDraw();
    loadTicket();

    gift.hidden = false;
    window.dispatchEvent(new Event('tac9:christmas-ticket-changed'));
    if (result || smokeFixture) acknowledgeVisibleAward();
    homeButton?.setAttribute('aria-expanded', 'true');
    bell?.setAttribute('aria-controls', 'christmasGift');
    bell?.setAttribute('aria-expanded', 'true');
    if (moveFocus) (result && state.claimed ? copy : !claimButton.hidden ? claimButton : !retry.hidden ? retry : dismiss).focus({preventScroll: true});
    return true;
  }
  function showNewTicket() {
    if (!onHomeScreen() || !gift.hidden || document.visibilityState !== 'visible') return;
    if (state?.awaitingPresentation && arrived && ready && !dismissedThisLaunch && (result || smokeFixture) && open(false)) {
      if (!state.claimed && document.activeElement === document.body) claimButton.focus({preventScroll:true});
    }
  }
  function arrivedAtHome() {
    arrived = true;
    if (state?.savedGift) loadTicket();
    showNewTicket();
  }
  function watchArrival() {
    const signal = window.TaC9ChristmasHomeArrival;
    if (signal && signal !== arrivalPromise) {
      arrivalPromise = signal;
      signal.then(arrivedAtHome);
    }
  }
  function resumeTicket() {
    if (!ready || riskPending()) return;
    if (state?.savedGift) { checkDraw(); loadTicket(); }
    showNewTicket();
  }
  function onReady() {
    ready = true;
    watchArrival();
    resumeTicket();
  }
  function appearanceChanged() {
    if (!isChristmas() || !state?.savedGift) {
      close();
      if (homeButton) homeButton.hidden = true;
      if (homeStatus) homeStatus.hidden = true;
      bell?.removeAttribute('aria-expanded');
      bell?.removeAttribute('aria-controls');
      return;
    }
    if (ready) checkDraw();
    loadTicket();
    bell?.setAttribute('aria-controls', 'christmasGift');
    bell?.setAttribute('aria-expanded', String(!gift.hidden));
  }
  claimButton.addEventListener('click', () => {
    if ((result || smokeFixture) && state.claim()) open();
  });
  copy.addEventListener('click', async () => {
    let copied = false;
    try {
      await navigator.clipboard.writeText(code.textContent);
      copied = true;
    } catch {
      const range = document.createRange();
      range.selectNodeContents(code);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      try { copied = document.execCommand('copy'); } catch { /* The code is selected for manual copying. */ }
    }
    const message = copied ? 'Copied' : 'Press Ctrl+C';
    copy.textContent = window.TaC9I18n?.t(message) || message;
  });
  homeButton?.addEventListener('click', () => {
    if (!homeButton.hidden && state?.savedGift) {
      returnFocus = homeButton;
      open();
    }
  });
  dismiss.addEventListener('click', close);
  window.addEventListener('keydown', event => {
    if (event.key === 'Escape' && !gift.hidden && !document.querySelector('.operation-overlay:not([hidden])')) close();
  });
  document.querySelector('.nav')?.addEventListener('click', event => {
    close();
    if (event.target.closest('[data-view="home"]')) requestAnimationFrame(showNewTicket);
  });
  window.addEventListener('tac9:christmas-home-arrival', arrivedAtHome, {once:true});
  watchArrival();
  window.addEventListener('tac9:workspace-reveal', onReady);
  window.addEventListener('tac9-startup-complete', onReady);
  window.addEventListener('tac9-risk-accepted', resumeTicket);
  window.addEventListener('tac9:appearancechange', appearanceChanged);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') { showNewTicket(); acknowledgeVisibleAward(); }
  });
  appearanceChanged();
  if (!document.getElementById('bootSplash')) {
    // Preview shells without a splash have no flight to wait for.
    if (!window.TaC9ChristmasHomeArrival) arrived = true;
    onReady();
  }
  window.TaC9ChristmasGift = {
    open,
    get pendingPresentation() {
      return !gift.hidden || (isChristmas() && state?.awaitingPresentation && !drawFailed && !dismissedThisLaunch);
    }
  };
})();
