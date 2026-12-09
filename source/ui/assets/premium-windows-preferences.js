(function(global) {
  'use strict';
  const categories = ['Desktop', 'Gaming', 'Preferences', 'System features'];
  const el = id => document.getElementById(id);
  const tr = word => global.TaC9I18n ? global.TaC9I18n.t(word) : word;
  let host, active = false, category = categories[0], search = '', sequence = 0;
  let recommendedOnly = false;
  let pending = '', lateRequest = '', timeout = 0, saving = null, rows = [], problem = '', receipt = null;
  let away = false, refreshAfterRead = false;
  const expanded = new Set();
  function element(tag, css, words, exact) {
    const node = document.createElement(tag);
    if (css) node.className = css;
    if (words !== undefined) node.textContent = words;
    if (exact) node.setAttribute('data-i18n-skip', '');
    return node;
  }
  function open(context) {
    host = context;
    global.clearTimeout(timeout); pending = ''; lateRequest = ''; problem = '';
    active = true; category = categories[0]; search = ''; recommendedOnly = false; receipt = null; rows = [];
    away = document.hidden; refreshAfterRead = false;
    expanded.clear();
    el('workspaceLayer').classList.add('windows-preferences');
    el('windowsSettingsShortcut').setAttribute('aria-expanded', 'true');
    showToolbar();
    if (saving) render(); else query();
  }
  function close() {
    active = false; pending = ''; lateRequest = ''; away = false; refreshAfterRead = false;
    global.clearTimeout(timeout);
    el('workspaceLayer').classList.remove('windows-preferences');
    el('windowsSettingsShortcut').setAttribute('aria-expanded', 'false');
  }
  function showToolbar() {
    const tools = '<div id="windowsPrefTabs" class="segment pref-tabs" role="group" aria-label="Windows Settings"></div>' +
      '<label class="search-box"><i data-lucide="search"></i><input id="windowsPrefSearch" type="search" placeholder="Search settings" aria-label="Search settings"></label>' +
      '<div class="pref-filter"><input type="checkbox" id="windowsPrefRecommended"><label for="windowsPrefRecommended">Recommended only</label></div>' +
      '<button type="button" id="windowsPrefRefresh" class="secondary-button"><i data-lucide="refresh-cw"></i>Refresh</button>';
    host.setWorkspaceChrome(tools, 'Recommendations come from TaC9’s PC. Each change applies to one setting.', 'Loading');
    categories.forEach(name => {
      const tab = element('button', name === category ? 'active' : '', tr(name));
      tab.type = 'button'; tab.dataset.prefCategory = name;
      tab.setAttribute('aria-pressed', String(name === category));
      tab.onclick = () => {
        category = name; search = ''; el('workspaceBody').scrollTop = 0;
        showToolbar(); render();
        el('windowsPrefTabs').querySelector('[aria-pressed=true]').focus();
      };
      el('windowsPrefTabs').append(tab);
    });
    const input = el('windowsPrefSearch'); input.value = search;
    input.oninput = () => { search = input.value; el('workspaceBody').scrollTop = 0; render(); };
    const filter = el('windowsPrefRecommended');
    filter.checked = recommendedOnly;
    filter.onchange = () => { recommendedOnly = filter.checked; el('workspaceBody').scrollTop = 0; render(); };
    el('windowsPrefRefresh').onclick = () => { receipt = null; query(); };
    host.iconRefresh();
  }
  function query() {
    if (!active || pending || saving) return;
    refreshAfterRead = false;
    const token = 'wp-query-' + (++sequence);
    global.clearTimeout(timeout); pending = token; lateRequest = ''; problem = '';
    render();
    if (!host.core.nativeRuntime) { pending = ''; problem = 'Open the Windows Suite to see your current settings.'; render(); return; }
    timeout = global.setTimeout(() => {
      if (!active || token !== pending) return;
      lateRequest = token; pending = ''; problem = 'Windows took too long to return these settings. Try refreshing.'; finishRead();
    }, 90000);
    try {
      if (host.core.postNative({ action:'query', key:'windowsPreferences', payload:{requestId:token} }) === false) throw new Error('Unable to connect to the Windows engine.');
    } catch (error) { pending = ''; global.clearTimeout(timeout); problem = error.message; finishRead(); }
  }
  function leaveWindow() { if (active) away = true; }
  function returnToWindow() {
    if (!active || !away || document.hidden) return;
    away = false;
    // A save already requests a new inventory after the write finishes.
    if (saving) return;
    if (pending) refreshAfterRead = true;
    else query();
  }
  global.addEventListener('blur', leaveWindow);
  global.addEventListener('focus', returnToWindow);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) leaveWindow();
    else returnToWindow();
  });
  function finishRead() {
    if (refreshAfterRead && !away && !document.hidden) query();
    else render();
  }
  function handleQuery(message) {
    if (message.key !== 'windowsPreferences') return false;
    const data = message.data || {};
    const expected = pending || lateRequest;
    if (!active || !expected || String(data.requestId) !== expected) return true;
    global.clearTimeout(timeout); pending = ''; lateRequest = ''; problem = '';
    if (message.success !== true || !Array.isArray(data.items)) problem = String(data.message || message.message || 'Windows could not read the settings.');
    else {
      const ids = new Set();
      const valid = data.items.every(row => {
        if (!row || typeof row.id !== 'string' || !row.id || ids.has(row.id) || !categories.includes(row.category) || !Array.isArray(row.options)) return false;
        ids.add(row.id); return true;
      });
      if (valid) {
        rows = data.items;
        if (receipt?.ok) {
          const current = rows.find(row => row.id === receipt.id);
          if (!current || (receipt.observed && (current.value !== receipt.observed.value || current.currentLabel !== receipt.observed.currentLabel))) receipt = null;
          else receipt.observed = current;
        }
      } else problem = 'Windows returned an incomplete settings list. Try refreshing.';
    }
    finishRead(); return true;
  }
  function handleResult(message) {
    if (message.key !== 'windowsSetPreference') return false;
    const data = message.data || {};
    if (!saving || String(data.requestId) !== saving.token) return true;
    const ok = message.success === true && data.success !== false;
    receipt = { id:saving.id, text:String(data.message || message.message || tr(ok ? 'Setting updated' : 'Setting needs attention')), ok,
      status:ok && typeof data.status === 'string' ? data.status : '', effect:ok && typeof data.effect === 'string' ? data.effect : '' };
    saving = null;
    if (active) query();
    return true;
  }
  function change(row, choice) {
    if (!active || saving || pending || problem || host.core.isBusy() || !rows.includes(row)) return;
    if (choice === 'restore' ? !row.canUndo : (!row.available || !row.options.some(option => option.id === choice))) return;
    const token = 'wp-change-' + Date.now() + '-' + (++sequence);
    saving = {id:row.id,token}; receipt = null;
    render();
    try {
      if (host.core.postNative({action:'run',key:'windowsSetPreference',payload:{id:row.id,choice,requestId:token}}) === false) throw new Error('Unable to connect to the Windows engine.');
    } catch (error) {
      handleResult({key:'windowsSetPreference',success:false,message:error.message,data:{requestId:token}});
    }
  }
  function recommendedOption(row) {
    if (row.available !== true || typeof row.recommendedChoice !== 'string' || !row.recommendedChoice) return null;
    return row.options.find(option => option.id === row.recommendedChoice) || null;
  }
  function makeRow(row) {
    const card = element('article','control-row pref-row');
    card.dataset.prefId = row.id;
    card.dataset.settingsRow = row.id;
    const copy = element('div','control-copy');
    copy.append(element('strong','',String(row.name || row.id)));
    if (row.description) copy.append(element('span','',String(row.description)));
    if (row.reason) copy.append(element('small','startup-reason',String(row.reason)));
    if (row.source) {
      const source = element('details','startup-details pref-source');
      source.open = expanded.has(row.id);
      source.append(element('summary','','Registry values'), element('pre','',String(row.source),true));
      source.firstElementChild.dataset.settingsControl = 'source';
      source.ontoggle = () => {
        if (!source.isConnected) return;
        if (source.open) expanded.add(row.id); else expanded.delete(row.id);
      };
      copy.append(source);
    }
    copy.insertAdjacentHTML('beforeend', host.sourceButton('preference:' + row.id, row.name || row.id, row.source || ''));
    const controls = element('div','pref-controls');
    const enabled = row.available === true && !saving && !pending && !problem && !host.core.isBusy();
    const current = row.options.find(opt => opt.id === row.value);
    const recommendation = recommendedOption(row);
    const hintId = 'pref-rec-' + row.id;
    if (recommendation) card.dataset.recommendedChoice = recommendation.id;
    if (row.options.length) {
      const select = element('select','pref-choice pref-value');
      select.dataset.settingsControl = 'value';
      select.setAttribute('aria-label', tr(row.name || row.id));
      if (recommendation) select.setAttribute('aria-describedby', hintId);
      if (!current) {
        const unknown = element('option','',row.currentLabel || 'Custom or unknown'); unknown.value = ''; unknown.disabled = true;
        unknown.selected = true; select.append(unknown);
      }
      row.options.forEach(opt => {
        const label = opt.label || opt.id;
        const option = element('option','',opt === recommendation ? label + ' (recommended)' : label);
        option.value = opt.id; option.selected = !!current && opt.id === current.id;
        select.append(option);
      });
      select.disabled = !enabled;
      select.onchange = () => {
        if (select.value && select.value !== row.value) change(row,select.value);
      };
      controls.append(select);
    }
    if (row.canUndo === true) {
      const restore = element('button','secondary-button pref-restore','Restore original');
      restore.type = 'button'; restore.disabled = Boolean(saving || pending || problem || host.core.isBusy());
      restore.dataset.settingsControl = 'restore';
      restore.onclick = () => change(row,'restore');
      controls.append(restore);
    }
    if (recommendation) {
      const hint = element('div','pref-recommendation');
      hint.id = hintId;
      if (typeof row.matchesRecommendation === 'boolean') hint.dataset.matches = String(row.matchesRecommendation);
      hint.append(element('span','', 'Recommended · ' + (recommendation.label || recommendation.id)));
      if (row.matchesRecommendation === true) {
        const check = element('span','pref-match','✓');
        check.setAttribute('aria-hidden','true');
        hint.append(check, element('span','pref-sr','Matches your current setting'));
      }
      controls.append(hint);
    }
    card.append(copy,controls);
    if (saving?.id === row.id || receipt?.id === row.id) {
      const failed = !saving && !receipt.ok;
      const note = element('small', 'setting-row-receipt ' + (failed ? 'startup-warning' : 'startup-receipt'));
      if (saving) note.textContent = tr('Saving…');
      else if (receipt.status) {
        note.append(element('span','',receipt.status));
        if (receipt.effect) note.append(' ', element('span','',receipt.effect));
      } else note.append(element('span','',receipt.text,true));
      note.setAttribute('role', failed ? 'alert' : 'status');
      card.append(note);
    }
    return card;
  }
  function render() {
    if (!active) return;
    const body = el('workspaceBody');
    const restorePosition = host.preserveSettingsPosition();
    el('windowsPrefRefresh').disabled = Boolean(saving || pending);
    body.replaceChildren();
    el('workspaceStatus').textContent = tr(saving ? 'Saving' : problem ? 'Needs attention' : pending ? 'Loading' : 'Ready');
    if ((pending && !rows.length) || problem) {
      const notice = element('div','loading-state',pending ? 'Reading current settings…' : problem);
      notice.setAttribute('role',problem ? 'alert' : 'status'); body.append(notice);
      if (!rows.length) return;
    }
    const filter = search.trim().toLocaleLowerCase();
    const visible = rows.filter(row => row.category === category && (!recommendedOnly || recommendedOption(row))
      && (!filter || [row.name,row.description,row.source,...row.options.map(opt => opt.label)].some(value => String(value || '').toLocaleLowerCase().includes(filter) || tr(value || '').toLocaleLowerCase().includes(filter))));
    if (!visible.length) {
      const empty = filter ? 'No settings match your search.' : recommendedOnly ? 'No recommendations for this PC in this category.' : 'No settings were reported in this category.';
      body.append(element('div','loading-state',empty));
      return;
    }
    const list = element('div','control-list');
    for (const row of visible) list.append(makeRow(row));
    body.append(list);
    host.iconRefresh();
    restorePosition();
  }
  global.TaC9WindowsPreferences = {open,close,render,handleQuery,handleResult};
})(window);
