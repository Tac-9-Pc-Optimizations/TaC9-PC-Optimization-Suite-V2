(function () {
  'use strict';

  const dialog = document.getElementById('optimizationSourceDialog');
  const title = document.getElementById('optimizationSourceTitle');
  const detail = document.getElementById('optimizationSourceDetail');
  const disclosure = document.getElementById('optimizationSourceDetails');
  const status = document.getElementById('optimizationSourceStatus');
  const retry = document.getElementById('optimizationSourceRetry');
  const panel = document.getElementById('optimizationSourcePanel');
  const files = document.getElementById('optimizationSourceFile');
  const pickerLabel = document.getElementById('optimizationSourcePickerLabel');
  const copyBar = document.getElementById('optimizationSourceCopyBar');
  const copyButton = document.getElementById('optimizationSourceCopy');
  const copyStatus = document.getElementById('optimizationSourceCopyStatus');
  const group = document.getElementById('optimizationSourceGroup');
  const controls = document.getElementById('optimizationSourceControl');
  const caption = document.getElementById('optimizationSourceCaption');
  const code = document.getElementById('optimizationSourceCode');
  const viewport = document.getElementById('optimizationSourceViewport');
  const closeButton = document.getElementById('optimizationSourceClose');
  const translate = text => window.TaC9I18n?.t(text) || text;
  let catalogRequest;
  let current;

  function loadCatalog() {
    if (!catalogRequest) {
      catalogRequest = fetch('./assets/optimization-source.json?v=3', { mode: 'same-origin' })
        .then(async response => {
          if (!response.ok) throw new Error('Source unavailable');
          const catalog = await response.json();
          if (catalog.version !== 2 || !catalog.topics || typeof catalog.topics !== 'object') throw new Error('Invalid source catalog');
          return catalog;
        })
        .catch(error => {
          catalogRequest = undefined;
          throw error;
        });
    }
    return catalogRequest;
  }

  function renderExcerpt() {
    if (!current?.entries?.length) return;
    const entry = current.entries[Number(files.value)];
    if (files.value === 'all') {
      code.textContent = current.entries.map(section => '===== ' + section.label + ' =====\n' + section.text).join('\n\n');
    } else {
      if (!entry) return;
      code.textContent = entry.text;
      caption.textContent = translate(entry.label);
    }
    copyStatus.textContent = '';
    viewport.scrollTo(0, 0);
  }
  function sections(catalog, key) {
    const entries = Object.hasOwn(catalog.topics, key) && catalog.topics[key];
    return Array.isArray(entries) && entries.every(entry =>
      typeof entry?.label === 'string' && entry.label.trim() && typeof entry.text === 'string' && entry.text.trim()
    ) ? entries : [];
  }
  function showTopic(view, key) {
    view.entries = sections(view.catalog, key);
    if (!view.entries.length && key === view.key && view.fallback) view.entries = [view.fallback];
    if (!view.entries.length) {
      panel.hidden = true;
      code.textContent = '';
      status.textContent = translate('Could not load the source for this control.');
      status.hidden = false;
      return;
    }
    files.replaceChildren();
    const fullProfile = key === 'personal';
    copyBar.hidden = !fullProfile;
    pickerLabel.textContent = translate(fullProfile ? 'Source section' : 'Action');
    if (fullProfile) files.add(new Option(translate('All source'), 'all'));
    view.entries.forEach((entry, index) => {
      files.add(new Option(translate(entry.label), String(index)));
    });
    files.parentElement.hidden = files.length === 1;
    caption.hidden = files.length > 1;
    status.hidden = true;
    panel.hidden = false;
    renderExcerpt();
  }

  async function loadTopic(view) {
    status.hidden = false;
    status.textContent = translate('Loading source…');
    panel.hidden = true;
    group.hidden = true;
    retry.hidden = true;
    controls.replaceChildren();
    files.replaceChildren();
    code.replaceChildren();
    caption.textContent = '';
    try {
      const catalog = view.catalog || await loadCatalog();
      if (current !== view || !dialog.open) return;
      view.catalog = catalog;
      const members = catalog.groups?.[view.key];
      if (Array.isArray(members)) {
        if (sections(catalog,view.key).length) controls.add(new Option(translate('Overview'), view.key));
        for (const member of members) {
          if (member.key !== view.key && sections(catalog,member.key).length) controls.add(new Option(translate(member.label), member.key));
        }
        group.hidden = controls.length < 2;
      }
      showTopic(view, controls.value || view.key);
    } catch {
      if (current !== view || !dialog.open) return;
      if (view.fallback) {
        view.catalog = {topics:{}};
        showTopic(view, view.key);
        view.catalog = undefined;
      } else status.textContent = translate('Could not load the source for this control.');
      retry.hidden = false;
    }
  }

  function open(key, trigger, context = {}, catalog) {
    const view = { key, trigger, catalog, fallback:context.fallback };
    current = view;
    const heading = context.title || 'Source code';
    title.textContent = heading;
    detail.textContent = context.details || '';
    disclosure.hidden = !detail.textContent;
    disclosure.open = false;
    disclosure.querySelector('summary').textContent = translate(key.startsWith('preference:') || key.startsWith('tweak:') ? 'Registry values' : 'Details');
    if (!dialog.open) dialog.showModal();
    if (window.TaC9TitleText) window.TaC9TitleText.attachTarget(title, { text: heading });
    window.TaC9SurfaceTrace?.attachTarget(closeButton);
    closeButton.focus({ preventScroll: true });
    return loadTopic(view);
  }

  function openTweak(item, trigger) {
    const key = 'tweak:' + item.id;
    const entries = [];
    for (const [label, source] of [
      ['Apply source', item.applySource],
      ['Reset source', item.resetSource],
      ['Undo source', item.undoSource]
    ]) {
      if (typeof source !== 'string' || !source.trim()) continue;
      entries.push({ label, text:source });
    }
    return open(key, trigger, { title: item.label, details: item.registryValues }, {
      topics: { [key]: entries }
    });
  }

  function close() {
    if (!dialog.open) return;
    const view = current;
    current = undefined;
    dialog.close();
    let trigger = view?.trigger;
    if (trigger?.dataset.personalChoice && !trigger.isConnected) {
      const menu = document.querySelector('[data-personal-choice="' + CSS.escape(trigger.dataset.personalChoice) + '"]');
      if (menu?.getClientRects().length) trigger = menu;
    }
    if (trigger && (!trigger.isConnected || !trigger.getClientRects().length)) {
      const candidates = Array.from(document.querySelectorAll('[data-optimization-source],[data-personal-source]')).filter(button =>
        (button.dataset.optimizationSource === view.key || ('tweak:' + button.dataset.personalSource) === view.key)
        && button.getClientRects().length > 0 && !button.disabled);
      trigger = candidates.find(button => button.dataset.sourceTitle === view.trigger.dataset.sourceTitle
        && button.dataset.sourceDetail === view.trigger.dataset.sourceDetail) ||
        candidates.find(button => button.dataset.sourceTitle === view.trigger.dataset.sourceTitle) || candidates[0];
    }
    trigger?.focus({ preventScroll: true });
  }

  document.addEventListener('click', event => {
    const trigger = event.target.closest?.('[data-optimization-source]');
    if (!trigger || trigger.disabled || dialog.contains(trigger)) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    const key = trigger.dataset.optimizationSource;
    const local = trigger.hasAttribute('data-source-inline') ? { topics: { [key]: [
      {label:trigger.dataset.sourceLabel, text:trigger.dataset.sourceInline}
    ] } } : undefined;
    open(key, trigger, {
      title: trigger.dataset.sourceTitle,
      details: trigger.dataset.sourceDetail,
      fallback: trigger.dataset.sourceFallback && {label:trigger.dataset.sourceLabel, text:trigger.dataset.sourceFallback}
    }, local);
  }, true);
  copyButton.addEventListener('click', async () => {
    const view = current;
    const selection = files.value;
    if (!view || copyBar.hidden || !code.textContent) return;
    let copied = false;
    const stillOpen = () => dialog.open && current === view && files.value === selection;
    try {
      await navigator.clipboard.writeText(code.textContent);
      copied = true;
    } catch {
      if (!stillOpen()) return;
      viewport.focus();
      const range = document.createRange();
      range.selectNodeContents(code);
      const selected = window.getSelection();
      selected.removeAllRanges();
      selected.addRange(range);
      try { copied = document.execCommand('copy'); } catch { /* Leave the source selected for Ctrl+C. */ }
      if (copied) copyButton.focus();
    }
    if (stillOpen()) copyStatus.textContent = translate(copied ? 'Source copied.' : 'Source selected. Press Ctrl+C to copy.');
  });
  files.addEventListener('change', renderExcerpt);
  controls.addEventListener('change', () => { if (current) showTopic(current, controls.value); });
  retry.addEventListener('click', () => { if (current) loadTopic(current); });
  closeButton.addEventListener('click', close);
  dialog.addEventListener('cancel', event => { event.preventDefault(); close(); });
  window.addEventListener('keydown', event => {
    if (dialog.open && event.key === 'Escape') {
      event.preventDefault();
      event.stopImmediatePropagation();
      close();
    }
  }, true);
  const outside = event => {
    const bounds = dialog.getBoundingClientRect();
    return event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom;
  };
  let backdropPress = false;
  dialog.addEventListener('pointerdown', event => { backdropPress = event.target === dialog && outside(event); });
  dialog.addEventListener('click', event => {
    if (backdropPress && event.target === dialog && outside(event)) close();
    backdropPress = false;
  });
  window.TaC9OptimizationSource = Object.freeze({ open, openTweak, loadCatalog });
})();
