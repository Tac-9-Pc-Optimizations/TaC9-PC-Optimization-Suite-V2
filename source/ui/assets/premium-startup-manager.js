(function (global) {
  'use strict';
  const tabs = {
    apps: { label: 'Startup apps', query: 'windowsStartupApps', set: 'windowsSetStartupApp' },
    tasks: { label: 'Scheduled tasks', query: 'windowsScheduledTasks', set: 'windowsSetScheduledTask' }
  };
  const pageSize = 30;
  const el = id => document.getElementById(id);
  const tr = value => global.TaC9I18n ? global.TaC9I18n.t(value) : value;
  const queryKeys = Object.values(tabs).map(tab => tab.query);
  let host = null;
  let active = false;
  let selected = 'apps';
  let serial = 0;
  let pending = '';
  let change = null;
  let receipt = null;
  let timer = 0;
  let items = [];
  let warnings = [];
  let error = '';
  let searches = { apps: '', tasks: '' };
  let page = 0;
  const expanded = new Set();

  function node(tag, className, text, raw) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text !== undefined) element.textContent = text;
    if (raw) element.setAttribute('data-i18n-skip', '');
    return element;
  }

  function invalidate(reset) {
    global.clearTimeout(timer);
    timer = 0;
    pending = '';
    if (reset) { items = []; warnings = []; page = 0; expanded.clear(); }
    error = '';
  }

  function open(context) {
    host = context;
    active = true;
    selected = 'apps';
    searches = { apps: '', tasks: '' };
    receipt = null;
    el('workspaceLayer').classList.add('startup-manager');
    load(true);
  }

  function close() {
    active = false;
    invalidate(true);
    el('workspaceLayer').classList.remove('startup-manager');
  }

  function toolbar() {
    host.setWorkspaceSource(selected === 'tasks' ? 'scheduled-tasks' : 'startup-manager', tabs[selected].label);
    const tools = '<div class="segment startup-tabs" role="group" aria-label="Startup Manager">' +
      '<button type="button" data-start-tab="apps">Startup apps</button><button type="button" data-start-tab="tasks">Scheduled tasks</button></div>' +
      '<label class="search-box"><i data-lucide="search"></i><input id="startupManagerSearch" type="search" placeholder="Search entries" aria-label="Search entries"></label>' +
      '<button class="secondary-button" id="startupManagerRefresh" type="button"><i data-lucide="refresh-cw"></i>Refresh</button>';
    host.setWorkspaceChrome(tools, 'Select an entry to see its command and source.', pending ? 'Loading' : 'Ready');
    el('workspaceToolbar').querySelectorAll('[data-start-tab]').forEach(button => {
      const isSelected = button.dataset.startTab === selected;
      button.classList.toggle('active', isSelected);
      button.setAttribute('aria-pressed', String(isSelected));
      button.onclick = () => {
        if (button.dataset.startTab === selected) return;
        selected = button.dataset.startTab;
        receipt = null;
        el('workspaceBody').scrollTop = 0;
        load(true);
        el('workspaceToolbar').querySelector('[data-start-tab="' + selected + '"]').focus();
      };
    });
    const input = el('startupManagerSearch');
    input.value = searches[selected];
    input.oninput = () => {
      searches[selected] = input.value;
      page = 0;
      el('workspaceBody').scrollTop = 0;
      render();
    };
    el('startupManagerRefresh').onclick = () => { receipt = null; load(); };
    host.iconRefresh();
  }

  function load(reset) {
    invalidate(reset);
    const token = String(++serial);
    pending = token;
    if (reset) toolbar();
    render();
    if (!host.core.nativeRuntime) {
      pending = '';
      error = 'Open the Windows Suite to read this inventory.';
      render();
      return;
    }
    const key = tabs[selected].query;
    timer = global.setTimeout(() => {
      if (pending !== token) return;
      pending = '';
      error = 'Windows took too long to return this inventory. Try refreshing.';
      render();
    }, 90000);
    try {
      if (host.core.postNative({ action: 'query', key, payload: { requestId: token } }) === false) throw new Error('Unable to connect to the Windows engine.');
    } catch (problem) {
      invalidate();
      error = problem.message;
      render();
    }
  }

  function handleQuery(message) {
    if (!queryKeys.includes(message.key)) return false;
    const data = message.data || {};
    if (!active || !pending || message.key !== tabs[selected].query || String(data.requestId) !== pending) return true;
    invalidate();
    if (!message.success || !Array.isArray(data.items)) {
      error = String(message.message || 'Windows could not read this inventory.');
    } else {
      items = data.items.filter(item => item && typeof item === 'object');
      const rawWarnings = Array.isArray(data.warnings) ? data.warnings : data.warnings ? [data.warnings] : [];
      warnings = rawWarnings.map(value => typeof value === 'string' ? value : value && value.message).filter(Boolean);
    }
    render();
    return true;
  }

  function handleResult(message) {
    if (!Object.values(tabs).some(tab => tab.set === message.key)) return false;
    const data = message.data || {};
    if (!change || change.key !== message.key || data.requestId !== change.token) return true;
    const success = message.success === true && data.success !== false;
    receipt = { id: change.id, tab: change.tab, success, text: String(data.message || message.message || tr(success ? 'Entry updated' : 'Entry needs attention')) };
    change = null;
    if (active && receipt.tab === selected) load();
    else if (active) render();
    return true;
  }

  function setEntry(item) {
    if (!active || change || pending || error || host.core.isBusy() || !items.includes(item)) return;
    const token = 'startup-' + Date.now() + '-' + (++serial);
    change = { key: tabs[selected].set, tab: selected, token, id: item.id };
    receipt = null;
    render();
    try {
      if (host.core.postNative({ action: 'run', key: change.key, payload: {id: item.id, enabled: !item.enabled, requestId: token} }) === false) throw new Error('Unable to connect to the Windows engine.');
    } catch (failure) {
      handleResult({key: change.key, success:false, message:failure.message, data:{requestId:token}});
    }
  }

  function addField(parent, label, value) {
    if (typeof value !== 'string' || !value.trim()) return;
    parent.append(node('dt', '', label), node('dd', '', value, true));
  }

  function renderEntry(item) {
    const row = node('article', 'control-row startup-entry');
    row.dataset.settingsRow = item.id;
    const copy = node('div', 'control-copy');
    const title = node('strong', '', String(item.name || item.id || tr('Unknown')), true);
    copy.append(title);
    const path = typeof item.path === 'string' ? item.path : '';
    const context = [item.scope, item.type, path].filter(value => typeof value === 'string' && value.trim());
    if (context.length) copy.append(node('span', 'startup-location', context.join(' · '), true));
    if (item.schedule) copy.append(node('small', '', String(item.schedule), true));
    const details = node('details', 'startup-details');
    details.append(node('summary', '', 'Entry details'));
    details.firstElementChild.dataset.settingsControl = 'details';
    details.open = expanded.has(item.id);
    details.ontoggle = () => {
      if (!details.isConnected) return;
      if (details.open) expanded.add(item.id); else expanded.delete(item.id);
    };
    const fields = node('dl', '');
    addField(fields, 'Command', item.action);
    addField(fields, 'Author', item.author);
    addField(fields, 'Source', item.source);
    addField(fields, 'Windows state', item.state);
    if (fields.children.length) { details.append(fields); copy.append(details); }
    if (item.reason) copy.append(node('small', 'startup-reason', String(item.reason), true));
    const key = (selected === 'tasks' ? 'task:' : 'startup:') + item.id;
    const entry = [item.name, path, item.source, item.schedule, item.state].filter(Boolean).join('\n');
    const label = selected === 'tasks' ? 'Scheduled command' : 'Startup command';
    const excerpt = item.action ? {label, text:item.action} : {label:'Entry details', text:entry || item.id};
    copy.insertAdjacentHTML('beforeend', host.sourceButton(key, item.name || tabs[selected].label, '', 'View source', excerpt));
    const action = node('div', 'startup-entry-action');
    const known = typeof item.enabled === 'boolean';
    const state = known ? (item.enabled ? 'Enabled' : 'Disabled') : 'Unknown';
    action.append(node('span', 'startup-state', state));
    const eligible = item.canChange === true && known && typeof item.id === 'string' && item.id.length > 0;
    if (eligible) {
      const button = node('button', 'windows-inline-switch startup-toggle');
      button.type = 'button';
      button.setAttribute('role', 'switch');
      button.setAttribute('aria-checked', String(item.enabled));
      button.setAttribute('aria-label', title.textContent);
      button.dataset.settingsControl = 'enabled';
      button.disabled = Boolean(change || pending || error || host.core.isBusy());
      button.onclick = () => setEntry(item);
      action.append(button);
    } else if (!item.reason) {
      action.append(node('small', '', 'View only'));
    }
    row.append(copy, action);
    const changing = change?.id === item.id && change.tab === selected;
    if (changing || (receipt?.id === item.id && receipt.tab === selected)) {
      const failed = !changing && !receipt.success;
      const note = node('small', 'setting-row-receipt ' + (failed ? 'startup-warning' : 'startup-receipt'), changing ? tr('Saving this change…') : receipt.text, !changing);
      note.setAttribute('role', failed ? 'alert' : 'status'); row.append(note);
    }
    return row;
  }

  function render() {
    if (!active) return;
    const body = el('workspaceBody');
    const restorePosition = host.preserveSettingsPosition();
    body.replaceChildren();
    const status = el('workspaceStatus');
    status.textContent = change ? tr('Saving') : pending ? tr('Loading') : error || warnings.length ? tr('Needs attention') : tr('Ready');
    if (receipt && receipt.tab === selected && !items.some(item => item.id === receipt.id)) {
      const note = node('p', receipt.success ? 'startup-receipt' : 'startup-warning', receipt.text, true);
      note.setAttribute('role', receipt.success ? 'status' : 'alert');
      body.append(note);
    }
    if ((pending && !items.length) || error) {
      const notice = node('div', 'loading-state', pending ? 'Reading Windows entries…' : error);
      notice.setAttribute('role', error ? 'alert' : 'status');
      body.append(notice);
      if (!items.length) return;
    }
    warnings.forEach(value => {
      const notice = node('p', 'startup-warning', value, true);
      notice.setAttribute('role', 'status');
      body.append(notice);
    });
    const search = searches[selected].trim().toLocaleLowerCase();
    const matches = items.filter(item => [item.name, item.path, item.action, item.author, item.schedule, item.scope, item.type, item.source, item.reason, item.state].some(value => String(value || '').toLocaleLowerCase().includes(search)));
    if (!matches.length) {
      body.append(node('div', 'loading-state', items.length ? 'No entries match your search.' : 'No entries were reported.'));
      return;
    }
    page = Math.min(page, Math.ceil(matches.length / pageSize) - 1);
    const start = page * pageSize;
    if (matches.length > pageSize) {
      const nav = node('div', 'startup-pages');
      const pageText = node('span', '', (start + 1) + '–' + Math.min(start + pageSize, matches.length) + ' / ' + matches.length, true);
      nav.append(pageText);
      for (const [label, step] of [['Previous', -1], ['Next', 1]]) {
        const button = node('button', 'secondary-button', label);
        button.type = 'button';
        button.disabled = step < 0 ? start === 0 : start + pageSize >= matches.length;
        button.onclick = () => {
          page += step;
          body.scrollTop = 0;
          render();
          body.querySelector('.startup-pages button:not(:disabled)')?.focus({ preventScroll: true });
        };
        nav.append(button);
      }
      body.append(nav);
    }
    const list = node('div', 'control-list');
    matches.slice(start, start + pageSize).forEach(item => list.append(renderEntry(item)));
    body.append(list);
    host.iconRefresh();
    restorePosition();
  }

  global.TaC9StartupManager = { open, close, render, handleQuery, handleResult };
})(window);
