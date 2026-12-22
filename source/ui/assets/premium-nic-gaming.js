(function (global) {
  'use strict';

  const catalogKey = 'windowsNicGaming';
  const actions = { apply: 'windowsApplyNicGaming', restore: 'windowsRestoreNicGaming' };
  const optionIds = ['interrupt-moderation', 'eee'];
  const guidFormat = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
  const el = id => document.getElementById(id);
  let host, active = false, serial = 0, timer = 0;
  let adapters = [], selectedId = '', queryId = '', pending = null;
  let optional = new Set(), confirmMode = '', receipt = null, error = '', reviewId = '';
  let inventorySearch = '', inventoryOpen = false;

  function open(context) {
    host = context;
    active = true;
    host.setWorkspaceChrome('', 'The connection test is read-only.', 'Reading adapters');
    el('workspaceLayer').classList.add('nic-workspace');
    el('workspaceBody').innerHTML = '<section id="nicSessionPanel"></section>' +
      '<details class="nic-advanced" id="nicAdvancedTools"><summary>Advanced tools</summary>' +
      '<details id="nicDriverTools"><summary>Driver settings</summary><div class="nic-driver-picker">' +
      '<label for="nicAdapterPicker">Network adapter</label><select id="nicAdapterPicker" class="pref-choice"></select>' +
      '<button class="secondary-button" id="nicScan" type="button">Scan adapters</button></div>' +
      '<section id="nicAdapterPanel" aria-label="Network adapter"></section></details>' +
      '<details><summary>Test with MW4 closed</summary><section id="nicConnectionPanel"></section></details>' +
      '<section id="nicMatchPanel"></section></details>';
    el('workspaceFooterActions').innerHTML = '<button type="button" class="secondary-button" id="nicDiagnostics"><i data-lucide="activity"></i> Gaming Network Diagnostics</button>';
    el('nicDiagnostics').onclick = host.openDiagnostics;
    host.iconRefresh();
    el('nicAdapterPicker').onchange = event => {
      selectedId = event.target.value;
      inventorySearch = '';
      reviewId = '';
      optional.clear();
      confirmMode = '';
      receipt = null;
      render();
    };
    el('nicScan').onclick = () => { if (!pending) scan(); };
    el('nicAdapterPanel').onclick = event => {
      const button = event.target.closest('button[data-nic-action]');
      if (!button || button.disabled) return;
      if (button.dataset.nicAction === 'full-profile') {
        reviewId = '';
        optional.clear();
        confirmMode = '';
        render();
      }
      else if (button.dataset.nicAction === 'cancel') {
        const mode = confirmMode;
        confirmMode = '';
        if (reviewId) { reviewId = ''; optional.clear(); }
        render();
        el('nic-' + mode)?.focus();
      }
      else if (button.dataset.nicAction === 'confirm') run();
      else if (allowed(button.dataset.nicAction)) {
        confirmMode = button.dataset.nicAction;
        render();
        el('nic-cancel')?.focus();
      }
    };
    el('nicAdapterPanel').onchange = event => {
      const input = event.target;
      const row = selected()?.settings?.find(s => s.id === input.dataset.nicOption);
      if (!row || !row.supported || (reviewId && row.id !== reviewId) || !optionIds.includes(row.id) || input.disabled || pending) return;
      if (input.checked) optional.add(row.id); else optional.delete(row.id);
      confirmMode = '';
      render();
    };
    global.TaC9NicSession?.open?.();
    global.TaC9Mw4MatchPanel.open(el('nicMatchPanel'));
    global.TaC9NicConnection?.open?.();
    if (pending) render(); else scan();
  }

  function close() {
    active = false;
    global.clearTimeout(timer);
    queryId = '';
    adapters = [];
    optional.clear();
    reviewId = '';
    confirmMode = '';
    global.TaC9NicSession?.close?.();
    global.TaC9Mw4MatchPanel.close();
    global.TaC9NicConnection?.close?.();
    el('workspaceLayer').classList.remove('nic-workspace');
  }

  function selected() { return adapters.find(adapter => adapter.id === selectedId); }

  function catalogCopy() {
    if (!active || queryId || error || pending) return [];
    return adapters.map(adapter => ({...adapter, settings:adapter.settings.map(setting => ({...setting}))}));
  }

  function review(adapterId,settingId) {
    if (!active || !adapterId || pending || queryId || error) return false;
    const adapter = adapters.find(item => item.id === adapterId);
    if (!adapter) return false;
    const restore = settingId === null;
    if (restore ? !adapter.canRestore : !adapter.settings.find(item => item.id === settingId)?.supported) return false;
    selectedId = adapterId;
    reviewId = restore ? '' : settingId;
    optional.clear();
    confirmMode = '';
    receipt = null;
    render();
    el('nicAdvancedTools').open = true;
    el('nicDriverTools').open = true;
    const target = restore ? el('nic-restore') : el('nic-' + settingId) || el('nic-row-' + settingId);
    target?.scrollIntoView({block:'center'});
    target?.focus({preventScroll:true});
    return Boolean(target);
  }

  function changes(adapter) {
    return (adapter?.settings || []).filter(s => (!reviewId || s.id === reviewId) && s.supported === true && s.needsChange === true && (!s.optional || optional.has(s.id)));
  }

  function allowed(mode) {
    const adapter = selected();
    if (!active || !adapter || !host.core.nativeRuntime || queryId || pending || error || host.core.isBusy()) return false;
    if (mode === 'restore') return !reviewId && adapter.canRestore === true;
    if (reviewId && adapter.restartPending) return false;
    return mode === 'apply' && adapter.canApply === true && (changes(adapter).length > 0 || (!reviewId && adapter.restartPending === true));
  }

  function scan() {
    if (!active || pending) return;
    const token = 'nic-scan-' + (++serial);
    global.clearTimeout(timer);
    queryId = token;
    error = '';
    confirmMode = '';
    render();
    global.TaC9NicSession?.refreshAdvice?.();
    try {
      if (!host.core.nativeRuntime) throw new Error('Open the Windows Suite to read this PC’s network adapters.');
      timer = global.setTimeout(() => {
        if (queryId !== token) return;
        queryId = '';
        error = 'Windows took too long to return the adapters. Scan again.';
        render();
        global.TaC9NicSession?.refreshAdvice?.();
      }, 90000);
      if (host.core.postNative({ action: 'query', key: catalogKey, payload: {requestId: token} }) === false)
        throw new Error('The Windows engine could not start the adapter scan.');
    } catch (problem) {
      global.clearTimeout(timer);
      queryId = '';
      error = problem.message;
      render();
      global.TaC9NicSession?.refreshAdvice?.();
    }
  }

  function handleQuery(message) {
    if (message.key !== catalogKey) return false;
    const data = message.data || {};
    if (!active || !queryId || data.requestId !== queryId) return true;
    global.clearTimeout(timer);
    queryId = '';
    if (!message.success || !Array.isArray(data.items)) error = message.message || 'Windows could not read the network adapters.';
    else {
      adapters = data.items.filter(adapter => adapter && typeof adapter.id === 'string' && guidFormat.test(adapter.id) &&
        adapter.id !== '00000000-0000-0000-0000-000000000000' && Array.isArray(adapter.settings));
      if (!selectedId) selectedId = adapters.find(adapter => adapter.id === data.preferredId)?.id || adapters[0]?.id || '';
      else if (!selected()) { selectedId = ''; reviewId = ''; optional.clear(); }
    }
    render();
    global.TaC9NicSession?.refreshAdvice?.();
    return true;
  }

  function run() {
    if (!allowed(confirmMode)) return;
    const request = { mode: confirmMode, id: selectedId, key: actions[confirmMode], requestId: 'nic-write-' + (++serial) };
    const payload = { id: selectedId, confirmRestart: true, requestId: request.requestId };
    if (confirmMode === 'apply') {
      payload.includeInterruptModeration = optional.has('interrupt-moderation');
      payload.includeEnergySavingOff = optional.has('eee');
      if (reviewId) payload.settingId = reviewId;
    }
    pending = request;
    confirmMode = '';
    receipt = null;
    render();
    global.TaC9NicSession?.refreshAdvice?.();
    try {
      if (host.core.postNative({ action: 'run', key: request.key, payload }) === false)
        throw new Error('The Windows engine could not start the adapter operation.');
    } catch (problem) {
      pending = null;
      receipt = {id: request.id, success: false, message: problem.message};
      scan();
    }
  }

  function handleResult(message) {
    if (!Object.values(actions).includes(message.key)) return false;
    const data = message.data || {};
    if (!pending || message.key !== pending.key || data.requestId !== pending.requestId || (data.id && data.id !== pending.id)) return true;
    const success = Boolean(message.success && data.success !== false);
    receipt = {id: pending.id, success, message: data.message || message.message || (success ? 'Adapter settings verified.' : 'The adapter operation stopped.')};
    pending = null;
    optional.clear();
    if (active) scan();
    return true;
  }

  function renderSettings(adapter) {
    const esc = host.escapeHtml;
    if (!adapter.settings.length) return '';
    const rows = adapter.settings.map(setting => {
      const canTest = (!reviewId || reviewId === setting.id) && setting.optional && optionIds.includes(setting.id) && setting.supported === true && adapter.canApply === true;
      const tradeoff = {'interrupt-moderation':'Disabling this can reduce packet processing delay and increase CPU use.',eee:'Disabling this can increase power use on an idle link.'};
      const explanation = setting.reason || (canTest && tradeoff[setting.id]);
      const check = canTest ? '<div class="nic-option"><input type="checkbox" id="nic-' + esc(setting.id) +
        '" data-nic-option="' + esc(setting.id) + '"' + (optional.has(setting.id) ? ' checked' : '') +
        (queryId || pending || confirmMode || error ? ' disabled' : '') + ' aria-label="Include ' + esc(setting.label) +
        ' in test"><label for="nic-' + esc(setting.id) + '">Include in test</label></div>' : '';
      return '<tr id="nic-row-' + esc(setting.id) + '" tabindex="-1"' + (reviewId === setting.id ? ' class="nic-reviewed-setting"' : '') + '><th scope="row">' + esc(setting.label) + '<small>' + esc(setting.keyword || '') + '</small>' +
        (explanation ? '<small>' + esc(explanation) + '</small>' : '') + '</th><td>' +
        esc(setting.current || 'Unavailable') + '</td><td>' + (setting.supported ? esc(setting.target) : 'Unavailable') +
        check + '</td></tr>';
    });
    return '<table class="nic-preview"><caption>TaC9 tuning options</caption><thead><tr><th scope="col">Property</th>' +
      '<th scope="col">Current</th><th scope="col">Profile target</th></tr></thead><tbody>' + rows.join('') + '</tbody></table>';
  }

  function driverInventory(panel, inventory) {
    const box = document.createElement('details');
    box.id = 'nicDriverInventory';
    box.className = 'panel blue-edge nic-inventory';
    box.open = inventoryOpen;
    box.ontoggle = () => { if (box.isConnected) inventoryOpen = box.open; };
    const rows = Array.isArray(inventory?.properties) ? inventory.properties : [];
    const title = document.createElement('summary');
    const available = inventory && inventory.status !== 'unavailable';
    title.textContent = 'All driver settings' + (available ? ' (' + rows.length + ')' : '');
    box.append(title);
    if (inventory?.reason || !available) {
      const reason = document.createElement('p');
      reason.textContent = inventory?.reason || 'Scan adapters to read the properties this driver exposes to Windows.';
      box.append(reason);
    }
    const tuning = panel.querySelector('.nic-preview');
    if (tuning) tuning.before(box);
    else panel.append(box);
    if (!rows.length) return;
    const info = document.createElement('p');
    const visible = rows.filter(property => property.visible).length;
    const hidden = rows.length-visible;
    info.textContent = visible + ' listed on the Windows Advanced tab · ' + hidden + (hidden === 1 ? ' hidden driver property' : ' hidden driver properties');
    box.append(info);
    const input = document.createElement('input');
    input.type = 'search';
    input.placeholder = 'Search driver settings';
    input.setAttribute('aria-label',input.placeholder);
    input.value = inventorySearch;
    const list = document.createElement('div');
    list.className = 'nic-inventory-table';
    function populate() {
      const query = input.value.trim().toLowerCase();
      const sorted = [...rows].sort((a,b) => Number(Boolean(b.visible))-Number(Boolean(a.visible)) ||
        String(a.displayName || a.keyword).localeCompare(String(b.displayName || b.keyword)));
      const table = document.createElement('table');
      table.className = 'nic-preview';
      const head = table.createTHead().insertRow();
      for (const name of ['Setting','Current value','Driver choices']) {
        const th = document.createElement('th'); th.scope = 'col'; th.textContent = name; head.append(th);
      }
      const body = table.createTBody();
      for (const property of sorted) {
        const name = property.displayName || property.keyword || 'Unnamed property';
        if (![name,property.keyword].some(s => String(s || '').toLowerCase().includes(query))) continue;
        const row = body.insertRow(), propertyName = document.createElement('th');
        propertyName.scope = 'row'; propertyName.textContent = name;
        if (!property.visible || (property.keyword && name !== property.keyword)) {
          const detail = document.createElement('small');
          detail.textContent = [property.keyword !== name ? property.keyword : '',property.visible ? '' : 'Hidden driver property'].filter(Boolean).join(' · ');
          propertyName.append(detail);
        }
        row.append(propertyName);
        const current = property.displayValue;
        row.insertCell().textContent = current != null && String(current).length ? String(current) : property.registryValues?.join(', ') || 'Unreported';
        const choices = property.validDisplayValues?.length ? property.validDisplayValues : property.validRegistryValues;
        const range = property.range;
        row.insertCell().textContent = choices?.length ? choices.join(' · ') :
          range?.min != null && range?.max != null ? String(range.min)+' – '+String(range.max) : '—';
      }
      list.replaceChildren(body.rows.length ? table : document.createTextNode('No matching driver settings.'));
    }
    input.oninput = () => { inventorySearch = input.value; populate(); };
    box.append(input,list);
    // Rendering can occur several times while the closed workspace reads its adapter.
    box.addEventListener('toggle', () => { if (box.open && !list.childNodes.length) populate(); });
    if (box.open) populate();
  }

  function render() {
    if (!active) return;
    const panel = el('nicAdapterPanel');
    const esc = host.escapeHtml;
    const adapter = selected();
    const focusId = panel.contains(document.activeElement) ? document.activeElement.id : '';
    const picker = el('nicAdapterPicker');
    picker.innerHTML = (!adapter ? '<option value="">Choose an adapter</option>' : '') + adapters.map(item =>
      '<option value="' + esc(item.id) + '">' + esc(item.name) + (item.status ? ' · ' + esc(item.status) : '') + '</option>').join('');
    picker.value = selectedId;
    picker.disabled = Boolean(!adapters.length || pending || queryId || error);
    el('nicScan').disabled = Boolean(queryId || pending || !host.core.nativeRuntime);
    el('workspaceStatus').textContent = pending ? 'Updating adapter' : queryId ? 'Reading adapters' : error ? 'Unavailable' : 'Ready';

    let html = '';
    if (error) html += '<p class="startup-warning" role="alert">' + esc(error) + '</p>';
    if (receipt?.id === selectedId) html += '<p class="' + (receipt.success ? 'startup-receipt' : 'startup-warning') +
      '" role="' + (receipt.success ? 'status' : 'alert') + '">' + esc(receipt.message) + '</p>';
    if (pending) html += '<p role="status">Waiting for Windows to finish updating the adapter…</p>';
    if (adapter) {
      const fields = [['Connection',adapter.medium],['Link speed',adapter.linkSpeed],['Driver provider',adapter.driverProvider],
        ['Driver version',adapter.driverVersion],['Driver date',adapter.driverDate]];
      html += '<div class="panel blue-edge nic-summary"><h3>' + esc(adapter.description || adapter.name) + '</h3><dl>' +
        fields.map(([label,value]) => '<div><dt>' + label + '</dt><dd>' + esc(value || 'Unavailable') + '</dd></div>').join('') + '</dl></div>';
      if (adapter.reason) html += '<p class="startup-warning">' + esc(adapter.reason) + '</p>';
      const reviewed = reviewId && adapter.settings.find(s => s.id === reviewId);
      if (reviewId) html += '<div class="nic-review"><p>Single-setting test · ' + esc(reviewed?.label || reviewId) +
        '. Applying this test changes only this driver property.</p><button type="button" data-nic-action="full-profile" class="secondary-button"' +
        (pending ? ' disabled' : '') + '>Return to full profile</button></div>';
      html += renderSettings(adapter);
      const count = changes(adapter).length;
      if (adapter.canApply && !pending && !error) html += '<p class="nic-delta">' +
        (reviewId && !reviewed?.supported ? 'The latest scan no longer reports this property as available.' :
          adapter.restartPending ? (reviewId ? 'Return to the full profile to finish the pending adapter restart.' : 'A previous change is waiting for the adapter to restart.') : count ?
          count + (count === 1 ? ' driver setting will change.' : ' driver settings will change.') : reviewed?.optional && reviewed?.needsChange && !optional.has(reviewId) ?
          'Select Include in test to apply this property.' : 'The selected settings already match.') + '</p>';
      if (adapter.canApply || adapter.hasBackup) html += '<div class="button-row nic-actions">' +
        '<button type="button" id="nic-apply" data-nic-action="apply" class="primary-button"' +
        (!allowed('apply') || confirmMode ? ' disabled' : '') + '>' + (reviewId ? 'Apply this setting' : 'Apply profile') + '</button>' +
        (reviewId ? '' : '<button type="button" id="nic-restore" data-nic-action="restore" class="secondary-button"' +
        (!allowed('restore') || confirmMode ? ' disabled' : '') + '>Restore original settings</button>') + '</div>';
      if (confirmMode) {
        const restore = confirmMode === 'restore';
        html += '<div class="panel gold-edge nic-confirm" role="group" aria-labelledby="nicConfirmHeading"><h3 id="nicConfirmHeading">' +
          (restore ? 'Restore original settings' : reviewId ? 'Apply ' + esc(reviewed?.label || reviewId) : 'Apply profile') + ' and restart ' + esc(adapter.name) +
          '?</h3>' + (restore ? '<p>TaC9 restores every driver property it saved for this adapter, including changes from earlier tests.</p>' : '') +
          '<p>Windows will briefly disconnect this adapter. A game or RustDesk session using it may disconnect.</p>' +
          '<div class="button-row"><button type="button" class="secondary-button" id="nic-cancel" data-nic-action="cancel">Cancel</button>' +
          '<button type="button" class="primary-button" id="nic-confirm" data-nic-action="confirm">' + (restore ? 'Restore and reconnect' : 'Apply and reconnect') + '</button></div></div>';
      }
    } else if (!error) {
      html += '<div class="loading-state" role="status">' + (queryId ? 'Reading network drivers…' :
        adapters.length ? 'Choose a network adapter to see its driver.' : 'Windows returned no network adapters.') + '</div>';
    }
    panel.innerHTML = html;
    if (adapter) driverInventory(panel,adapter.driverInventory);
    if (focusId) el(focusId)?.focus({preventScroll:true});
    global.TaC9NicConnection?.render?.();
  }

  global.TaC9NicGaming = { open, close, render, handleQuery, handleResult, adapters:catalogCopy, review };
})(window);
