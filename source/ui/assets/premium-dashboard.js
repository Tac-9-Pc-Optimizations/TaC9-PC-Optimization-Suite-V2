(() => {
  'use strict';
  const core = window.TaC9Core;
  const root = document.getElementById('dashboardOverview');
  const facts = document.getElementById('dashboardFacts');
  const status = document.getElementById('dashboardStatus');
  const refresh = document.getElementById('dashboardRefresh');
  const manager = document.getElementById('dashboardTaskManager');
  const screen = root.closest('.view');
  let busy = false;
  let loaded = false;
  let timer;

  function el(tag, text, className) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text != null) node.textContent = text;
    return node;
  }
  const present = v => v !== null && v !== undefined && v !== '';
  const value = v => present(v) ? String(v) : 'Unavailable';
  const numeric = v => present(v) && Number.isFinite(Number(v)) && Number(v) >= 0;
  const unit = (v, name) => numeric(v) ? Number(v).toLocaleString() + ' ' + name : null;
  const gib = bytes => numeric(bytes) ? (Number(bytes) / 1073741824).toLocaleString(undefined, {maximumFractionDigits:1}) + ' GiB' : null;
  function reportedValue(tag, raw, className) {
    const node = el(tag, value(raw), className);
    if (present(raw)) node.dataset.i18nSkip = '';
    return node;
  }
  function modelTitle(text) {
    const name = reportedValue('span', text, 'dashboard-model-title');
    name.setAttribute('role','img');
    name.dataset.tac9TitleMaxLines = '2';
    name.dataset.tac9TitleMaxLineLength = '43';
    return name;
  }
  function card(parent, label, title, wide = false) {
    const box = el('section', null, 'dashboard-fact' + (wide ? ' dashboard-wide' : ''));
    const heading = el('h3', label, 'panel-title');
    heading.setAttribute('aria-label',label);
    box.append(heading);
    if (title) {
      const model = el('strong', null, 'dashboard-model');
      model.append(modelTitle(title === 'Unavailable' ? null : title));
      box.append(model);
    }
    parent.append(box);
    return box;
  }
  function fields(parent, pairs) {
    const dl = el('dl');
    for (const [name, raw, literal] of pairs) {
      const row = el('div');
      row.append(el('dt', name), literal ? reportedValue('dd', raw) : el('dd', value(raw)));
      dl.append(row);
    }
    parent.append(dl);
  }
  function meter(parent, used, total, label) {
    if (!numeric(used) || !numeric(total) || Number(total) <= 0) return;
    const bar = el('progress');
    bar.max = Number(total);
    bar.value = Math.min(Number(used), Number(total));
    bar.setAttribute('aria-label', label);
    if (bar.value / bar.max >= 0.9) bar.dataset.full = '';
    parent.append(bar);
  }
  function uptime(seconds) {
    if (!numeric(seconds)) return null;
    const mins = Math.floor(seconds / 60);
    return (mins >= 1440 ? Math.floor(mins / 1440) + 'd ' : '') + Math.floor(mins / 60) % 24 + 'h ' + mins % 60 + 'm';
  }
  function render(data) {
    const {windows:w = {}, device = {}, cpu = {}, memory:m = {}, board = {}, security = {}, power = {}} = data;
    const group = document.createDocumentFragment();
    fields(card(group, 'Windows', value(w.edition)), [
      ['Version', w.version], ['Build', w.build], ['System', w.architecture], ['Device type', device.type],
      ['Installed', w.installed ? String(w.installed).slice(0,10) : null]
    ]);
    fields(card(group, 'Processor', value(cpu.name)), [
      ['Vendor', cpu.vendor, true], ['Cores', cpu.cores], ['Threads', cpu.threads], ['Clock', unit(cpu.clockMHz, 'MHz')],
      ['L2 cache', unit(cpu.l2KB, 'KiB')], ['L3 cache', unit(cpu.l3KB, 'KiB')]
    ]);
    const ram = card(group, 'Memory', gib(m.totalBytes));
    fields(ram, [['In use', gib(m.usedBytes)], ['Available', gib(m.availableBytes)], ['Modules', m.modules], ['Speed', unit(m.speedMTs, 'MT/s')], ['Type', m.type]]);
    meter(ram, m.usedBytes, m.totalBytes, 'Memory in use');
    const gpus = Array.isArray(data.gpus) && data.gpus.length ? data.gpus : [{}];
    for (const gpu of gpus) fields(card(group, 'Graphics', value(gpu.name)), [['Vendor', gpu.vendor, true], ['Dedicated memory', gib(gpu.vramBytes)], ['Driver', gpu.driver, true]]);
    const platform = card(group, 'Platform and security', [board.manufacturer, board.model].filter(Boolean).join(' '), true);
    fields(platform, [['BIOS', board.bios, true], ['Firmware', board.firmware], ['Secure Boot', security.secureBoot], ['Virtualization-based security', security.vbs],
      ['Memory integrity', security.memoryIntegrity], ['Power plan', power.plan, true], ['Uptime', uptime(power.uptimeSeconds)]]);
    const storage = card(group, 'Storage', null, true);
    storage.classList.add('dashboard-storage');
    const volumes = Array.isArray(data.volumes) ? data.volumes : [];
    if (!volumes.length) storage.append(el('span', 'No drive information available.'));
    for (const v of volumes) {
      const disk = el('div', null, 'dashboard-volume');
      const name = el('strong', null, 'dashboard-model');
      name.append(modelTitle([v.letter, v.label].filter(Boolean).join(' ')));
      if (v.system) name.append(el('span', '(system drive)', 'dashboard-system-drive'));
      disk.append(name);
      fields(disk, [['Model', v.model, true], ['Connection', v.bus, true], ['Format', v.fileSystem, true], ['Used space', gib(v.usedBytes)], ['Free space', gib(v.freeBytes)], ['Total capacity', gib(v.totalBytes)]]);
      meter(disk, v.usedBytes, v.totalBytes, 'Used space on ' + v.letter);
      storage.append(disk);
    }
    facts.replaceChildren(group);
    facts.hidden = false;
    root.classList.add('has-facts');
  }
  function request() {
    if (busy || !core.nativeRuntime) return;
    busy = true;
    refresh.disabled = true;
    status.textContent = 'Reading system information…';
    core.postNative({action:'query', key:'dashboardSnapshot'});
    timer = window.setTimeout(() => {
      busy = false;
      refresh.disabled = false;
      status.textContent = 'Windows is taking longer to respond. You can refresh again.';
    }, 30000);
  }
  function receive(message) {
    if (message.key === 'openTaskManager' && message.type === 'operationResult') {
      if (!message.success) status.textContent = message.message || 'Task Manager could not open.';
      return true;
    }
    if (message.type !== 'query' || message.key !== 'dashboardSnapshot') return false;
    clearTimeout(timer);
    busy = false;
    refresh.disabled = false;
    if (message.success && message.data && message.data.windows) {
      render(message.data);
      loaded = true;
      status.textContent = '';
    } else status.textContent = message.message || 'Windows could not return system information. Try Refresh.';
    return true;
  }
  function loadWhenVisible() {
    if (!loaded && screen.classList.contains('active') && !document.body.classList.contains('booting')) request();
  }
  refresh.addEventListener('click', request);
  manager.addEventListener('click', () => core.postNative({action:'run', key:'openTaskManager'}));
  if (core.nativeRuntime) {
    const watch = new MutationObserver(loadWhenVisible);
    watch.observe(screen, {attributes:true,attributeFilter:['class']});
    watch.observe(document.body, {attributes:true,attributeFilter:['class']});
  } else {
    refresh.disabled = true;
    manager.disabled = true;
  }
  window.TaC9Dashboard = {receive};
  loadWhenVisible();
})();
