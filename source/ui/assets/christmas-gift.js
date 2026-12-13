(() => {
  'use strict';
  const gift = document.getElementById('christmasGift');
  const ticket = gift.querySelector('.gift-ticket');
  const dismiss = gift.querySelector('[data-gift-dismiss]');
  const bell = document.getElementById('notificationsButton');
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
  const savedResultKey = 'tac9.christmasGift.2026.result';
  const couponCode = 'TaC-_-9 Christmas23';
  const display = text => window.TaC9I18n?.t(text) || text;
  const isChristmas = () => document.documentElement.dataset.tac9Theme === 'christmas';
  let ready = false;
  let shownThisLaunch = false;
  let drawRequested = false, drawPending = false, drawFailed = false, drawTimer;
  let result;

  function validResult(data) {
    return data?.campaign === 'christmas-2026' && ['claret','evergreen','tartan'].includes(data.gift) && typeof data.redeemed === 'boolean' &&
      ((data.prize === 'discount' && data.claimCode === couponCode) ||
       (data.prize === 'free-opti' && /^TAC9-GIFT-[A-F0-9]{32}$/i.test(data.claimCode)));
  }
  try {
    const cache = JSON.parse(localStorage.getItem(savedResultKey));
    if (validResult(cache)) result = cache;
  } catch { /* The server can return the same receipt when storage is unavailable. */ }

  function loadTicket() {
    if (!isChristmas()) return;
    const winner = result?.prize === 'free-opti';
    const onHome = !document.getElementById('bootSplash');
    const art = winner && onHome ? './assets/christmas-free-opti.webp' : ticket.dataset.src;
    if (ticket.getAttribute('src') !== art) ticket.setAttribute('src', art);
    heading.textContent = display(winner ? 'You won a free TaC9 OS Level 3 Opti!' : 'You won $50 off TaC9 OS Level 3 Opti!');
    instructions.textContent = display(winner && result.redeemed ? 'This winning ticket has already been redeemed.' : 'Open a support ticket in the TaC9 Discord and include this code.');
    code.textContent = result?.claimCode || couponCode;
    fileNote.hidden = !winner;
    if (winner) fileNote.textContent = result.winnerFile ?
      display('Winner file') + ' · ' + result.winnerFile :
      display('Your winning code is saved. Retry the prize check to save Winner Free Opti.txt in your TaC9 Opti folder.');
    let message = '';
    if (!result && drawPending) message = 'Checking this PC for a free Level 3 upgrade…';
    if (drawFailed && !result) message = 'Your $50 coupon is ready. Reconnect to check this PC for the free upgrade.';
    if (drawFailed && winner) message = 'Your saved winning code is available. Reconnect to refresh the receipt.';
    drawStatus.textContent = display(message);
    drawStatus.hidden = !message;
    retry.hidden = drawPending || !(drawFailed || (winner && !result.winnerFile));
  }

  function drawEnded(data) {
    if (data?.type !== 'christmasGiftDraw' || !drawRequested || !state?.savedGift) return;
    clearTimeout(drawTimer);
    drawPending = false;
    if (data.status === 'ok' && validResult(data)) {
      state.confirmSelection(data.gift);
      result = {campaign:data.campaign, gift:data.gift, prize:data.prize, claimCode:data.claimCode, redeemed:data.redeemed,
        winnerFile:typeof data.winnerFile === 'string' ? data.winnerFile : ''};
      try {localStorage.setItem(savedResultKey, JSON.stringify(result));} catch { /* Still accessible in this window. */ }
      drawFailed = false;
    } else {
      drawFailed = data.status !== 'preview' && data.status !== 'closed';
    }
    loadTicket();
  }
  function checkDraw() {
    if (drawRequested || !state?.savedGift || !isChristmas() || !window.chrome?.webview?.postMessage) return;
    drawRequested = true; drawPending = true; drawFailed = false;
    drawTimer = setTimeout(() => drawEnded({type:'christmasGiftDraw',status:'unavailable'}), 20000);
    try {window.chrome.webview.postMessage(JSON.stringify({action:'christmasGiftDraw',gift:state.savedGift}));}
    catch {drawEnded({type:'christmasGiftDraw',status:'unavailable'});}
  }
  window.chrome?.webview?.addEventListener('message', event => drawEnded(event.data));
  window.addEventListener('tac9:christmas-present-opened', checkDraw);
  retry.addEventListener('click', () => { if (!drawPending) {drawRequested = false; checkDraw(); loadTicket();} });
  function close() {
    if (gift.hidden) return;
    if (gift.contains(document.activeElement)) bell?.focus({preventScroll: true});
    gift.hidden = true;
    bell?.setAttribute('aria-expanded', 'false');
  }
  function open(moveFocus = true) {
    if (!isChristmas() || !ready || !state?.savedGift) return false;
    checkDraw();
    loadTicket();
    claimButton.hidden = state.claimed;
    redemption.hidden = !state.claimed;
    gift.hidden = false;
    shownThisLaunch = true;
    bell?.setAttribute('aria-controls', 'christmasGift');
    bell?.setAttribute('aria-expanded', 'true');
    if (moveFocus) (state.claimed ? copy : claimButton).focus({preventScroll: true});
    return true;
  }
  function onReady() {
    ready = true;
    if (!gift.hidden) loadTicket();
    if (state?.selectedThisLaunch && !shownThisLaunch) open(false);
    if (state?.selectedThisLaunch && !gift.hidden && !state.claimed &&
        !document.getElementById('bootSplash') && document.activeElement === document.body)
      claimButton.focus({preventScroll:true});
  }
  function appearanceChanged() {
    if (!isChristmas() || !state?.savedGift) {
      close();
      bell?.removeAttribute('aria-expanded');
      bell?.removeAttribute('aria-controls');
      return;
    }
    loadTicket();
    bell?.setAttribute('aria-controls', 'christmasGift');
    bell?.setAttribute('aria-expanded', String(!gift.hidden));
  }
  claimButton.addEventListener('click', () => {
    if (state.claim()) open();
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
  dismiss.addEventListener('click', close);
  window.addEventListener('keydown', event => {
    if (event.key === 'Escape' && !gift.hidden && !document.querySelector('.operation-overlay:not([hidden])')) close();
  });
  document.querySelector('.nav')?.addEventListener('click', close);
  window.addEventListener('tac9:workspace-reveal', onReady);
  window.addEventListener('tac9-startup-complete', onReady);
  window.addEventListener('tac9:appearancechange', appearanceChanged);
  appearanceChanged();
  if (!document.getElementById('bootSplash')) onReady();
  window.TaC9ChristmasGift = {open};
})();
