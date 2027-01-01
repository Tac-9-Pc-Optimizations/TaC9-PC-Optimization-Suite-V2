// Post-event Home and bell use only the original Round 2 ticket on this PC.
(() => {
  'use strict';
  const home = document.getElementById('homeChristmasTicket');
  const bell = document.getElementById('notificationsButton');
  const original = document.getElementById('christmasGift');
  const t = value => window.TaC9I18n?.t(value) || value;
  const campaign = 'christmas-2026-round-2';
  const webview = window.chrome?.webview;
  let priorPick = false;
  try {
    const saved = JSON.parse(localStorage.getItem('tac9.christmasGift.2026.round2.pick'));
    priorPick = ['claret','evergreen','tartan'].includes(saved?.gift);
  } catch { /* A lost local marker does not prevent a server lookup. */ }

  // Reuse the original art, copy control, and official support link. No draw
  // module is loaded, and no personal code is persisted in the WebView.
  const dialog = document.createElement('dialog');
  dialog.id = 'archivedChristmasTicket';
  dialog.setAttribute('aria-labelledby', 'christmasGiftTitle');
  dialog.setAttribute('aria-describedby', 'christmasTicketNotice');
  const select = selector => original.querySelector(selector);
  const title = select('h2');
  const status = select('[data-gift-draw-status]');
  const retry = select('[data-gift-draw-retry]');
  const close = select('[data-gift-dismiss]');
  const picture = select('.gift-ticket');
  const redemption = select('.gift-redemption');
  const code = select('.gift-code code');
  const copy = select('[data-gift-copy]');
  const support = select('.gift-actions a');
  const label = document.createElement('div');
  label.className = 'ticket-season';
  label.textContent = t('Christmas 2026');
  status.id = 'christmasTicketNotice';
  status.setAttribute('role','status');
  status.hidden = false;
  retry.textContent = t('Try again');
  close.textContent = t('Close');
  support.textContent = t('Open TaC9 Discord');
  support.classList.add('ticket-support');
  const actions = document.createElement('div');
  actions.className = 'ticket-buttons';
  actions.append(retry,support,close);
  select('#christmasGiftInstructions').remove();
  select('[data-gift-file]').remove();
  select('.gift-actions').remove();
  const art = document.createElement('div');
  art.className = 'ticket-art';
  const stamp = select('[data-gift-code-overlay]');
  stamp.hidden = false;
  art.append(picture,stamp);
  dialog.append(label,title,art,status,redemption,actions);
  original.replaceWith(dialog);
  home.setAttribute('aria-controls',dialog.id);
  home.setAttribute('aria-haspopup','dialog');
  home.setAttribute('title',t('Check this PC for an existing Christmas coupon'));
  const icon = home.querySelector('i,svg');
  home.replaceChildren(...(icon ? [icon] : []), document.createTextNode(t('My Christmas coupon')));
  const blocked = () => document.body.hasAttribute('data-risk-pending') || !!document.getElementById('bootSplash');
  home.hidden = false;

  let pending = false, timeout;
  let opener;
  function clearTicket() {
    code.textContent = '';
    copy.textContent = t('Copy code');
    stamp.textContent = '';
    art.hidden = redemption.hidden = support.hidden = retry.hidden = true;
    picture.removeAttribute('src');
    title.textContent = t('My Christmas coupon');
  }
  function failed(reason) {
    clearTicket();
    const messages = {
      busy: 'Too many checks at once. Wait a minute and try again.',
      identity: 'Windows could not identify this PC. Reopen the Suite and try again.',
      connection: 'Check your internet connection and try again.',
      timeout: 'The coupon service took too long to respond. Try again.'
    };
    status.textContent = t(messages[reason] || 'We couldn’t verify your coupon. Your ticket hasn’t changed. Try again later.');
    retry.hidden = false;
  }
  function receive(data) {
    if (!pending || data?.type !== 'christmasGiftLookup') return;
    clearTimeout(timeout);
    pending = false;
    if (!dialog.open) return;
    if (data.campaign !== campaign) return failed();
    if (data.status === 'missing') {
      title.textContent = t('No coupon found on this PC');
      status.textContent = t('Check on the PC that opened the present. If you changed PCs, contact TaC9 support on Discord.');
      support.hidden = false;
      return;
    }
    const winner = data.prize === 'free-opti';
    const pattern = winner ? /^TAC9-R2-WIN-[0-9A-F]{32}$/ : /^TAC9-R2-50-[0-9A-F]{32}$/;
    if (data.status !== 'ok' || (!winner && data.prize !== 'discount') ||
        typeof data.redeemed !== 'boolean' || typeof data.claimCode !== 'string' ||
        !pattern.test(data.claimCode)) return failed(data.reason);
    priorPick = true;
    title.textContent = t(winner ? 'Free TaC9 OS Level 3 Opti' : '$50 off TaC9 OS Level 3 Opti');
    if (data.redeemed) {
      status.textContent = t('This coupon has already been redeemed.');
      return;
    }
    picture.src = winner ? './assets/christmas-free-opti.webp' : './assets/christmas-discount.webp';
    art.hidden = false;
    stamp.textContent = data.claimCode;
    status.textContent = t('Open a private TaC9 Discord ticket and include your code.');
    code.textContent = data.claimCode;
    support.hidden = redemption.hidden = false;
  }
  webview?.addEventListener('message',event => receive(event.data));
  function check() {
    clearTicket();
    status.textContent = t('Checking this PC for your original coupon…');
    if (pending) return;
    pending = true;
    const error = reason => receive({type:'christmasGiftLookup',campaign,status:'unavailable',reason});
    timeout = setTimeout(() => error('timeout'),18000);
    try { webview.postMessage(JSON.stringify({action:'christmasGiftLookup'})); }
    catch { error('connection'); }
  }
  function open(button) {
    if (blocked() || (button === bell && !priorPick)) return false;
    if (dialog.open) return true;
    opener = button;
    opener?.setAttribute('aria-expanded','true');
    clearTicket();
    dialog.showModal();
    window.dispatchEvent(new Event('tac9:christmas-ticket-changed'));
    check();
    return true;
  }
  home.addEventListener('click',() => open(home));
  close.addEventListener('click',() => dialog.close());
  retry.addEventListener('click',() => { if (!pending) check(); });
  dialog.addEventListener('close',() => {
    clearTicket();
    status.textContent = '';
    opener?.setAttribute('aria-expanded','false');
    if (opener?.isConnected && !opener.hidden) opener.focus({preventScroll:true});
    window.dispatchEvent(new Event('tac9:christmas-ticket-changed'));
  });
  copy.addEventListener('click',async () => {
    const value = code.textContent;
    if (!dialog.open || !value || redemption.hidden) return;
    try {
      await navigator.clipboard.writeText(value);
      if (code.textContent === value) copy.textContent = t('Copied');
    } catch {
      if (code.textContent !== value) return;
      const range = document.createRange();
      range.selectNodeContents(code);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      copy.textContent = t('Press Ctrl+C');
    }
  });
  window.TaC9ChristmasGift = {open:() => open(bell), get pendingPresentation() {return dialog.open;}};
})();
