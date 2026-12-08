(function (global) {
  'use strict';
  const inventory = 'windowsNicConnection', probe = 'windowsTestNicConnection';
  const enable = 'windowsResetNicTeredo', restore = 'windowsRestoreNicTeredo';
  const savedKey = 'tac9.connection-baseline.v1';
  let openPanel = false, serial = 0, current = null, baseline = null, latest = null;
  let waiting = {}, confirmation = '', notice = '', readError = '';
  const el = id => document.getElementById(id);
  const core = () => global.TaC9Core;

  function node(tag, content, cls) {
    const n = document.createElement(tag);
    if (content != null) n.textContent = content;
    if (cls) n.className = cls;
    return n;
  }
  function button(text, fn, primary, disabled) {
    const b = node('button', text, primary ? 'primary-button' : 'secondary-button');
    b.type = 'button'; b.disabled = !!disabled; b.onclick = fn; return b;
  }
  function note(text, live = false) {
    const p = node('p', text);
    if (live) p.setAttribute('role', 'status');
    return p;
  }
  function validRun(run) {
    return run && typeof run.route?.alias === 'string' && Number.isInteger(run.route.index)
      && typeof run.route.gateway === 'string' && Number.isFinite(Date.parse(run.measuredAt))
      && Array.isArray(run.samples) && run.samples.length > 0 && run.samples.length <= 2
      && run.samples.every(r => r && typeof r.label === 'string' && typeof r.address === 'string' &&
        r.sent === 12 && Number.isInteger(r.received) && r.received >= 0 && r.received <= r.sent &&
        [r.averageMs, r.jitterMs, r.maxMs].every(v => v == null || (Number.isFinite(v) && v >= 0)) &&
        Number.isFinite(r.lossPercent) && r.lossPercent >= 0 && r.lossPercent <= 100);
  }
  function sameRoute(a, b) {
    return a && b && a.index === b.index && a.alias === b.alias && a.gateway === b.gateway && a.network === b.network;
  }
  function format(n, unit) { return Number.isFinite(n) ? n + unit : '—'; }
  function send(key, payload = {}, purpose = '') {
    if (waiting[key]) return;
    const requestId = 'network-' + (++serial);
    const writing = key === enable || key === restore;
    const item = {requestId, purpose};
    waiting[key] = item;
    if (key === inventory) readError = '';
    confirmation = '';
    render();
    try {
      if (!core()?.nativeRuntime) throw new Error('Open the Windows Suite to read the current connection.');
      item.timer = global.setTimeout(() => {
        if (waiting[key] !== item) return;
        delete waiting[key];
        const msg = 'Windows has not returned a result. Refresh the connection before trying again.';
        if (key === inventory) readError = msg; else notice = msg;
        if (writing) current = null;
        render();
      }, 90000);
      if (core().postNative({action: writing ? 'run' : 'query', key, payload: {...payload, requestId}}) === false)
        throw new Error('The Windows engine could not start this request.');
    } catch (e) {
      delete waiting[key]; global.clearTimeout(item.timer);
      if (key === inventory) readError = e.message; else notice = e.message;
      render();
    }
  }
  function handle(m) {
    if (![inventory, probe, enable, restore].includes(m.key)) return false;
    const item = waiting[m.key], data = m.data || {};
    if (!item || data.requestId !== item.requestId) return true;
    delete waiting[m.key]; global.clearTimeout(item.timer);
    if (m.key === inventory) {
      current = m.success && data.teredo ? data : null;
      readError = current ? '' : (m.message || 'Windows could not read this connection.');
    } else if (m.key === probe) {
      if (m.success && validRun(data)) {
        if (item.purpose === 'baseline') {
          baseline = data; latest = null; notice = 'Baseline saved on this PC.';
          try { global.localStorage.setItem(savedKey, JSON.stringify(baseline)); }
          catch { notice = 'Baseline is available for this visit. Local storage is unavailable.'; }
        } else { latest = data; notice = 'Retest complete.'; }
      } else { notice = m.message || 'Windows could not complete the test.'; }
    } else {
      notice = data.message || m.message || 'Check the current Teredo mode.';
      if (openPanel) send(inventory);
    }
    render(); return true;
  }
  function appendRun(parent, label, run, reference) {
    const title = node('h4', label + ' · ' + new Date(run.measuredAt).toLocaleTimeString());
    parent.append(title, note(run.route.alias + (run.route.network ? ' · ' + run.route.network : '')));
    const compare = reference && sameRoute(reference.route, run.route);
    if (reference && !compare) parent.append(note('The route changed. Capture a new baseline on this connection to compare results.'));
    const table = node('table', null, 'nic-preview');
    const head = table.createTHead().insertRow();
    ['Destination', 'Mean ping', 'Variation', 'Peak', 'Unanswered'].forEach(s => head.append(node('th', s)));
    const body = table.createTBody();
    for (const r of run.samples) {
      const row = body.insertRow();
      const first = node('th', r.label); first.scope = 'row'; first.append(node('small', r.address)); row.append(first);
      const prior = compare && reference.samples.find(v => v.address === r.address && v.label === r.label);
      for (const [field, unit] of [['averageMs',' ms'],['jitterMs',' ms'],['maxMs',' ms'],['lossPercent','%']]) {
        const cell = row.insertCell(); cell.textContent = format(r[field], unit);
        if (field === 'lossPercent') cell.append(node('small', (r.sent-r.received) + '/' + r.sent));
        if (prior && Number.isFinite(prior[field]) && Number.isFinite(r[field])) {
          const diff = Math.round((r[field] - prior[field])*10)/10;
          cell.append(node('small', diff ? (diff > 0 ? '+' : '') + diff + (field === 'lossPercent' ? ' pp' : ' ms') : 'Unchanged'));
        }
      }
    }
    parent.append(table);
  }
  function render() {
    const panel = el('nicConnectionPanel');
    if (!openPanel || !panel) return;
    const openDetails = panel.querySelector('details')?.open || false;
    const box = node('section', null, 'panel blue-edge nic-summary');
    box.append(node('h3','Test with MW4 closed'), note('Measure ping, variation, and missed replies to your gateway and Cloudflare (1.1.1.1). Save a baseline, change one setting, then retest on the same connection.'));
    if (current?.route) box.append(note('Windows route · ' + current.route.alias + (current.route.network ? ' · ' + current.route.network : '')));
    const busy = Object.keys(waiting).length > 0 || core()?.isBusy?.();
    const ready = current?.route && !busy && !confirmation;
    const buttons = node('div', null, 'button-row');
    buttons.append(button(baseline ? 'New baseline' : 'Test baseline', () => {
      if (baseline) { confirmation = 'baseline'; render(); } else send(probe,{confirmProbe:true},'baseline');
    }, !baseline, !ready), button('Retest and compare', () => send(probe,{confirmProbe:true},'after'), !!baseline, !ready || !baseline));
    box.append(buttons);
    if (confirmation === 'baseline') box.append(note('Replace the saved baseline with a new measurement?'), button('Replace baseline', () => send(probe,{confirmProbe:true},'baseline'), true), button('Cancel',cancel));
    if (waiting[probe]) box.append(note('Testing the active route · 12 pings per destination…',true));
    if (baseline) appendRun(box, 'Baseline', baseline, null);
    if (latest) appendRun(box, 'Retest', latest, baseline);
    if (baseline || latest) box.append(note('Variation is the mean change between consecutive replies. A device can ignore ping requests. A short test can vary between runs.'));
    if (notice) box.append(note(notice,true));
    const details = node('details', null, 'panel gold-edge nic-summary');
    details.open = openDetails || (!!confirmation && confirmation !== 'baseline');
    details.append(node('summary', 'Windows connection and Teredo'));
    if (waiting[inventory]) details.append(note('Reading the current Windows connection…',true));
    if (current) {
      const t = current.teredo;
      const fields = [['Gateway', current.route?.gateway],['IPv4 MTU', current.mtu],['IPv4 DNS',current.dns?.join(', ')],
        ['IPv6 adapter binding',current.ipv6Binding],['Global receive-side scaling',current.globalRss],['Teredo mode',t.type],
        ['Tunnel state',t.state],['IP Helper',t.ipHelper]];
      const dl = node('dl');
      for (const [label,value] of fields) { const d=node('div'); d.append(node('dt',label),node('dd',value || 'Unavailable')); dl.append(d); }
      details.append(dl, note(t.reason));
      const controls = node('div',null,'button-row');
      for (const [key,available,text] of [[enable,t.canEnable,'Enable Teredo client'],[restore,t.canRestore,'Restore Teredo']]) {
        if (available) controls.append(button(text, () => { confirmation=key; render(); }, false, busy || !!confirmation));
      }
      details.append(controls);
      if (confirmation === enable || confirmation === restore) {
        const key = confirmation;
        details.append(note(key === enable ? 'Enable Windows Teredo client mode for software that needs IPv6 tunneling?' : 'Restore the disabled Teredo mode saved on this PC?'),
          button('Confirm', () => send(key,{confirmTeredo:true}), true), button('Cancel',cancel));
      }
    }
    if (waiting[enable] || waiting[restore]) details.append(note('Waiting for Windows to verify Teredo…',true));
    if (readError || current?.routeNote) box.append(note(readError || current.routeNote,true));
    if (!current?.route || readError) box.append(button('Refresh connection', () => send(inventory), false, !!busy));
    else details.append(button('Refresh connection', () => send(inventory), false, !!busy));
    panel.replaceChildren(box, details);
  }
  function cancel() { confirmation=''; render(); }
  function open() {
    openPanel = true; current = null; readError = ''; notice = ''; confirmation = '';
    try { const saved = JSON.parse(global.localStorage.getItem(savedKey)); if (validRun(saved)) baseline = saved; } catch {}
    send(inventory);
  }
  function close() {
    openPanel=false; confirmation='';
    for (const key of [inventory,probe]) { global.clearTimeout(waiting[key]?.timer); delete waiting[key]; }
  }
  global.TaC9NicConnection = {open,close,render,handleQuery:handle,handleResult:handle};
})(window);
