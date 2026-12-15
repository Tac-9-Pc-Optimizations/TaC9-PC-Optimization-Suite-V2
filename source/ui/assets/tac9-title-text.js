(function (global) {
  'use strict';

  const svgNamespace = 'http://www.w3.org/2000/svg';
  const resizeObservers = new WeakMap();
  const intersectionObservers = new WeakMap();
  let nextTitleId = 0;
  let suiteRoot = null;
  let healthRoot = null;
  let scanQueued = false;
  const interactiveTitleSelector = [
    '.dashboard-links .dashboard-link-label',
    '.dashboard-fact .dashboard-model-title',
    '.system-strip .system-cell > strong',
    '.command-catalog .action-copy > strong',
    '.repair-stage strong',
    '.config-strip .config-field > strong',
    '.gpu-hero h2',
    '.gpu-action-grid .gpu-action > span > strong',
    '.gpu-action-grid .gpu-action > small',
    '.install-steps .step-copy > strong',
    '.install-steps .step-status',
    '.score-copy > strong',
    '[data-screen="suite"] .metric > label',
    '[data-screen="suite"] .metric > strong',
    '.timeline .event strong',
    '.progress-copy .task',
    '.progress-copy > h2',
    '.summary-stat > label',
    '.summary-stat > strong',
    '.repair-note > strong',
    '.selection-summary > strong',
    '.safety-item > div > strong',
    '.panel-head > .panel-meta',
    '.sidebar-system .system-mini-row > span',
    '.sidebar-system .system-mini-row > strong',
    '.installer-top .segment > button',
    '.islc-actions .islc-action > span > strong',
    '.social-grid .social-name',
    '.sidebar-system > .label',
    '.operation-kicker',
    '.operation-head h2',
    '.operation-stage > strong',
    '.operation-stage > span',
    '.operation-total-time > span',
    '#gpuDetectedMark'
  ].join(',');
  const directTextContainerSelector = [
    '.panel-title',
    '.config-action .primary-button',
    '.title-update',
    '.view-header .header-actions > button',
    '.installer-footer .button-row > button',
    '.search-row > button',
    '.list-footer > button',
    '.repair-side > button',
    '.header-statuses > button',
    '.view-header .status-pill',
    '.inline-state',
    '.sidebar-system > .ready',
    '.component-row .state'
  ].join(',');
  const supportingTitleSelector = [
    '.app label:not(.table-row):not(.search-box):not(.suite-language-control):not(.cleanup-choice):not(.app-updater-exclude)',
    '.command-catalog .action-state > strong',
    '.command-catalog .action-state > span',
    '.gpu-hero .model',
    '.preset-row > strong',
    '.preset-row > span',
    '.preset-row > b',
    '.table-head > span',
    '.workspace-heading > h2',
    '.workspace-status',
    '.confirm-dialog > h2',
    '.confirm-choice > strong',
    '.confirm-warning > strong',
    '.result-toast > div > strong',
    '.operation-safety-warning > span'
  ].join(',');
  const premiumCopySelector = [
    '.score-copy > span',
    '.selection-summary > span',
    '.safety-item > div > span',
    '.progress-copy > p',
    '.repair-note',
    '.operation-head p',
    '.operation-foot p',
    '.progress-number',
    '.operation-percent'
  ].join(',');
  const premiumValueSelector = [
    '.view strong:not([data-tac9-title-text])',
    '.view b:not([data-tac9-title-text])',
    '.workspace-layer strong:not([data-tac9-title-text])',
    '.workspace-layer b:not([data-tac9-title-text])',
    '.sidebar-system strong:not([data-tac9-title-text])',
    '.statusbar .status-ready',
    '.statusbar .status-right > span',
    '.driver-info > span',
    '.operation-metrics strong:not([data-tac9-title-text])',
    '.operation-percent',
    '.license-body strong:not([data-tac9-title-text])',
    '.confirm-dialog strong:not([data-tac9-title-text])',
    '.result-toast strong:not([data-tac9-title-text])'
  ].join(',');
  const healthAutomaticTitleSelector = [
    '.source-badge b',
    '.health-badge b',
    '.health-summary > span',
    '#healthSummaryResult',
    '.summary-facts > div > span',
    '.component-copy > b',
    '.finding b',
    '.panel-head > .panel-meta'
  ].join(',');
  const healthSupportingTitleSelector = [
    '#drivePanelTitle',
    '#dialogTitle',
    '#scanTitle',
    '.scan-stages b',
    '.scan-result b',
    '#monitorStatus'
  ].join(',');
  const healthPremiumValueSelector = [
    '.view-content strong:not([data-tac9-title-text])',
    '.view-content b:not([data-tac9-title-text])',
    '.view-content em:not([data-tac9-title-text])',
    '.health-footer strong:not([data-tac9-title-text])',
    '.scan-dialog #scanPercent',
    '.component-dialog strong:not([data-tac9-title-text])'
  ].join(',');

  function svgNode(name, attributes) {
    const node = document.createElementNS(svgNamespace, name);
    Object.entries(attributes || {}).forEach(entry => node.setAttribute(entry[0], String(entry[1])));
    return node;
  }

  function addStops(gradient, stops) {
    stops.forEach(stop => gradient.append(svgNode('stop', { offset: stop[0], 'stop-color': stop[1] })));
  }

  function normalizeText(value) {
    return String(value == null ? '' : value).replace(/\s+/g, ' ').trim();
  }

  function directSvg(host) {
    return Array.from(host.children || []).find(child => child.classList && child.classList.contains('tac9-title-svg')) || null;
  }

  function titleParts(host, source) {
    if (host.closest('.nav-label')) {
      // Navigation keeps the approved blue face and blue-only moving trim.
      return [{ text: source, tone: 'blue' }];
    }
    if (host.classList.contains('boot-title') && (!global.TaC9I18n || global.TaC9I18n.language === 'en')) {
      return [
        { text: 'TaC9', tone: 'silver' },
        { text: 'System', tone: 'blue' },
        { text: 'Preparation', tone: 'gold' }
      ];
    }

    const words = source.split(/\s+/).filter(Boolean);
    if (words.length < 2) return [{ text: source, tone: 'blue' }];
    const requestedSplit = Number.parseInt(host.dataset.tac9TitleSplitAt || '1', 10);
    const splitAt = Math.max(1, Math.min(words.length - 1, Number.isFinite(requestedSplit) ? requestedSplit : 1));
    return [
      { text: words.slice(0, splitAt).join(' '), tone: 'blue' },
      { text: words.slice(splitAt).join(' '), tone: 'gold' }
    ];
  }

  function titleLines(host, source) {
    const maximumLines = Math.max(1, Number.parseInt(host.dataset.tac9TitleMaxLines || '1', 10) || 1);
    const maximumCharacters = Math.max(12, Number.parseInt(host.dataset.tac9TitleMaxLineLength || '34', 10) || 34);
    if (maximumLines === 1 || source.length <= maximumCharacters) return [source];

    const words = source.split(/\s+/).filter(Boolean);
    const desiredLines = Math.min(maximumLines, Math.max(1, Math.ceil(source.length / maximumCharacters)));
    const targetLength = Math.ceil(source.length / desiredLines);
    const lines = [];
    let current = '';
    words.forEach(word => {
      const candidate = current ? current + ' ' + word : word;
      if (current && candidate.length > targetLength && lines.length < desiredLines - 1) {
        lines.push(current);
        current = word;
      } else {
        current = candidate;
      }
    });
    if (current) lines.push(current);
    return lines.length ? lines : [source];
  }

  function appendText(svg, parts, attributes, faceId) {
    const text = svgNode('text', Object.assign({
      x: 0,
      y: 64,
      'font-size': 62,
      'paint-order': 'stroke fill',
      'stroke-linejoin': 'round',
      'stroke-miterlimit': 2,
      'xml:space': 'preserve',
      style: 'white-space:pre'
    }, attributes));
    if (global.TaC9I18n && global.TaC9I18n.language === 'ar') {
      text.setAttribute('direction', 'rtl');
      text.setAttribute('unicode-bidi', 'plaintext');
    }

    const lines = Array.isArray(parts[0]) ? parts : [parts];
    const baseX = Number.parseFloat(attributes && attributes.x) || 0;
    const baseY = Number.parseFloat(attributes && attributes.y) || 64;
    lines.forEach((line, lineIndex) => {
      line.forEach((part, partIndex) => {
        const tspan = svgNode('tspan');
        tspan.textContent = (partIndex ? ' ' : '') + part.text;
        if (partIndex === 0) {
          tspan.setAttribute('x', String(baseX));
          tspan.setAttribute('y', String(baseY + lineIndex * 72));
        }
        if (faceId) {
          tspan.setAttribute('data-tac9-tone', part.tone);
          const edge = part.tone === 'blue' ? '#f4c900' : part.tone === 'gold' ? '#0758ad' : '#f4c900';
          tspan.setAttribute('fill', 'url(#tac9-title-' + part.tone + '-' + faceId + ')');
          tspan.setAttribute('stroke', edge);
          tspan.setAttribute('stroke-width', '2.8');
        }
        text.append(tspan);
      });
    });
    svg.append(text);
    return text;
  }

  function cropSvg(svg) {
    const face = svg.querySelector('.tac9-title-face');
    if (!face || !face.isConnected) return false;
    let box;
    try { box = face.getBBox(); } catch (_) { return false; }
    if (!box || box.width < 1 || box.height < 1) return false;
    const left = Math.floor(box.x - 8);
    const top = Math.floor(box.y - 9);
    const width = Math.ceil(box.width + 22);
    const height = Math.ceil(box.height + 24);
    svg.setAttribute('viewBox', [left, top, width, height].join(' '));
    svg.setAttribute('width', String(width));
    svg.setAttribute('height', String(height));
    svg.style.setProperty('--tac9-title-ratio', String(width / height));
    return true;
  }

  function watchHost(host) {
    if ('ResizeObserver' in global && !resizeObservers.has(host)) {
      const resizeObserver = new ResizeObserver(() => {
        const svg = directSvg(host);
        if (svg) global.requestAnimationFrame(() => cropSvg(svg));
      });
      resizeObserver.observe(host);
      resizeObservers.set(host, resizeObserver);
    }
    if ('IntersectionObserver' in global && !intersectionObservers.has(host)) {
      const intersectionObserver = new IntersectionObserver(entries => {
        if (!entries.some(entry => entry.isIntersecting)) return;
        const svg = directSvg(host);
        if (svg) global.requestAnimationFrame(() => cropSvg(svg));
      });
      intersectionObserver.observe(host);
      intersectionObservers.set(host, intersectionObserver);
    }
  }

  function buildTitle(host, source, force) {
    if (!(host instanceof global.Element)) return null;
    // Replacing an interactive label with text would discard the input and its event listeners.
    if (host.tagName === 'LABEL' && (host.closest('.plan-choices') || host.querySelector('input, select, textarea, button'))) return null;
    const candidate = source || host.dataset.i18nTitleSource || host.dataset.tac9TitleValue || host.textContent;
    const localize = global.TaC9I18n && !host.hasAttribute('data-i18n-skip');
    const sourceValue = localize ? global.TaC9I18n.titleSource(host, candidate) : normalizeText(candidate);
    const textValue = normalizeText(localize ? global.TaC9I18n.t(sourceValue) : sourceValue);
    host.dataset.i18nTitleSource = sourceValue;
    if (!textValue) return null;
    const current = directSvg(host);
    const surfaceTrace = Array.from(host.children || []).find(child => child.classList && child.classList.contains('tac9-surface-trace')) || null;
    if (!force && current && host.dataset.tac9TitleValue === textValue) return current;

    const titleId = ++nextTitleId;
    const readableLabel = !host.matches('h1, .boot-title');
    const lines = titleLines(host, textValue);
    const parts = lines.map(line => titleParts(host, line));
    const svg = svgNode('svg', {
      class: 'tac9-title-svg',
      viewBox: '0 0 800 90',
      preserveAspectRatio: host.dataset.tac9TitleAlign === 'center' ? 'xMidYMid meet' : document.documentElement.dir === 'rtl' ? 'xMaxYMid meet' : 'xMinYMid meet',
      'aria-hidden': 'true',
      focusable: 'false'
    });
    const definitions = svgNode('defs');
    if (readableLabel) svg.dataset.tac9Readable = 'true';
    const blue = svgNode('linearGradient', { id: 'tac9-title-blue-' + titleId, x1: 0, y1: 0, x2: 0, y2: 1 });
    addStops(blue, readableLabel
      ? [['0%', '#4775ff'], ['30%', '#416eff'], ['65%', '#426dff'], ['100%', '#416eff']]
      : [['0%', '#0040ff'], ['30%', '#0030ff'], ['65%', '#0015b8'], ['100%', '#0028ef']]);
    const gold = svgNode('linearGradient', { id: 'tac9-title-gold-' + titleId, x1: 0, y1: 0, x2: 0, y2: 1 });
    addStops(gold, [['0%', '#f3e6b8'], ['32%', '#ecd286'], ['68%', '#dfbd66'], ['100%', '#ebd290']]);
    const silver = svgNode('linearGradient', { id: 'tac9-title-silver-' + titleId, x1: 0, y1: 0, x2: 0, y2: 1 });
    addStops(silver, [['0%', '#f1f4f8'], ['45%', '#d9e1eb'], ['100%', '#c8d2df']]);
    definitions.append(blue, gold, silver);
    svg.append(definitions);

    appendText(svg, parts, { class: 'tac9-title-depth', x: 3.6, y: 69, fill: '#000', stroke: '#000', 'stroke-width': 9 });
    appendText(svg, parts, { class: 'tac9-title-bezel', x: 0, y: 64, fill: '#020407', stroke: '#010203', 'stroke-width': 7 });
    appendText(svg, parts, { class: 'tac9-title-face', x: 0, y: 64 }, titleId);
    [
      ['tac9-title-trace tac9-title-trace-blue-trail', '3.1'],
      ['tac9-title-trace tac9-title-trace-blue-core', '1.05'],
      ['tac9-title-trace tac9-title-trace-gold-trail', '3.1'],
      ['tac9-title-trace tac9-title-trace-gold-core', '1.05']
    ].forEach(spec => {
      appendText(svg, parts, {
        class: spec[0],
        x: 0,
        y: 64,
        fill: 'none',
        'stroke-width': spec[1],
        'paint-order': 'stroke'
      });
    });

    host.classList.add('tac9-title-text');
    host.dataset.tac9TitleText = '';
    host.dataset.tac9TitleValue = textValue;
    host.dataset.tac9TitleLineCount = String(lines.length);
    host.setAttribute('aria-label', textValue);
    host.replaceChildren(svg);
    if (surfaceTrace) host.append(surfaceTrace);
    global.requestAnimationFrame(() => cropSvg(svg));
    global.setTimeout(() => cropSvg(svg), 80);
    watchHost(host);
    return svg;
  }

  function ensureTitle(host) {
    const svg = directSvg(host);
    if (svg) return svg;
    const source = normalizeText(global.TaC9I18n ? global.TaC9I18n.originalText(host) : host.textContent) || host.dataset.i18nTitleSource || host.dataset.tac9TitleValue;
    return buildTitle(host, source, true);
  }

  function attachTarget(host, options) {
    if (!(host instanceof global.Element)) return null;
    const settings = options || {};
    const current = directSvg(host);
    const source = settings.text || (current ? host.dataset.i18nTitleSource || host.dataset.tac9TitleValue : global.TaC9I18n ? global.TaC9I18n.originalText(host) : host.textContent);
    host.dataset.tac9TitleText = '';
    if (settings.auto) host.dataset.tac9TitleAuto = '';
    else host.removeAttribute('data-tac9-title-auto');
    if (settings.center) host.dataset.tac9TitleAlign = 'center';
    if (settings.splitAt) host.dataset.tac9TitleSplitAt = String(settings.splitAt);
    return buildTitle(host, source, false);
  }

  function attachSelectors(root, selectors, options) {
    const scope = root && root.querySelectorAll ? root : document;
    const results = [];
    selectors.forEach(selector => scope.querySelectorAll(selector).forEach(host => {
      const result = attachTarget(host, options);
      if (result) results.push(result);
    }));
    return results;
  }

  function wrapDirectText(root, selector, options) {
    const scope = root && root.querySelectorAll ? root : document;
    scope.querySelectorAll(selector).forEach(container => {
      const textNodes = Array.from(container.childNodes).filter(node => node.nodeType === 3 && normalizeText(node.nodeValue));
      textNodes.forEach(node => {
        const span = document.createElement('span');
        span.textContent = normalizeText(global.TaC9I18n ? global.TaC9I18n.originalText(node) : node.nodeValue);
        node.replaceWith(span);
        attachTarget(span, options);
      });
    });
  }

  function attachSuite(root) {
    suiteRoot = root && root.querySelectorAll ? root : document;
    const bootTitle = suiteRoot.querySelector('.boot-title');
    if (bootTitle) attachTarget(bootTitle, { auto: true, center: true });
    attachSelectors(suiteRoot, interactiveTitleSelector.split(','), {});
    attachSelectors(suiteRoot, supportingTitleSelector.split(','), {});
    suiteRoot.querySelectorAll('.installer-top .segment > button, .social-grid .social-name, #gpuDetectedMark').forEach(host => {
      host.dataset.tac9TitleAlign = 'center';
      const svg = directSvg(host);
      if (svg) svg.setAttribute('preserveAspectRatio', 'xMidYMid meet');
    });
    wrapDirectText(suiteRoot, '.panel-title', {});
    wrapDirectText(suiteRoot, '.primary-button, .secondary-button', { center: true });
    wrapDirectText(suiteRoot, '.config-action .primary-button', { center: true });
    wrapDirectText(suiteRoot, ".title-update, .view-header .header-actions > button, .view-header .status-pill, .inline-state, .installer-footer .button-row > button, .search-row > button, .list-footer > button, .repair-side > button, .sidebar-system > .ready", { center: true });
    suiteRoot.querySelectorAll(premiumCopySelector).forEach(host => host.classList.add('tac9-premium-copy'));
    suiteRoot.querySelectorAll(premiumValueSelector).forEach(host => host.classList.add('tac9-premium-value'));
    return suiteRoot.querySelectorAll('[data-tac9-title-text]').length;
  }

  function attachHealth(root) {
    healthRoot = root && root.querySelectorAll ? root : document;
    attachSelectors(healthRoot, ['.health-page-wordmark'], {});
    attachSelectors(healthRoot, healthAutomaticTitleSelector.split(','), {});
    attachSelectors(healthRoot, healthSupportingTitleSelector.split(','), {});
    wrapDirectText(healthRoot, '.health-tab', { center: true });
    wrapDirectText(healthRoot, '.panel-title', {});
    wrapDirectText(healthRoot, '.primary-button, .outline-button, .period-control > button', { center: true });
    wrapDirectText(healthRoot, '.header-statuses > button, .component-row .state', { center: true });
    healthRoot.querySelectorAll('.health-summary > small, .component-copy > small, .live-reading > b, .live-reading > small, .finding small, .summary-facts > div > strong').forEach(host => host.classList.add('tac9-premium-copy'));
    healthRoot.querySelectorAll(healthPremiumValueSelector).forEach(host => host.classList.add('tac9-premium-value'));
    return healthRoot.querySelectorAll('[data-tac9-title-text]').length;
  }

  function updateText(host, value) {
    if (!(host instanceof global.Element)) return false;
    const next = normalizeText(value);
    if (!next) return false;
    if (host.hasAttribute('data-tac9-title-text')) {
      if ((host.dataset.i18nTitleSource || host.dataset.tac9TitleValue) === next && directSvg(host)) return false;
      attachTarget(host, { text: next, auto: host.classList.contains('boot-title') });
      return true;
    }
    if (normalizeText(host.textContent) === next) return false;
    host.textContent = next;
    return true;
  }

  function rescan() {
    scanQueued = false;
    if (suiteRoot) attachSuite(suiteRoot);
    if (healthRoot) attachHealth(healthRoot);
    document.querySelectorAll('[data-tac9-title-text]').forEach(ensureTitle);
  }

  function queueRescan() {
    if (scanQueued) return;
    scanQueued = true;
    global.requestAnimationFrame(rescan);
  }

  function mutationNeedsRescan(record) {
    const target = record.target && record.target.nodeType === Node.ELEMENT_NODE ? record.target : record.target.parentElement;
    if (!target || target.closest('.tac9-title-svg, .tac9-surface-trace')) return false;
    if (target.matches('[data-tac9-title-text]')) return !directSvg(target);
    if (target.matches(directTextContainerSelector)) {
      return Array.from(record.addedNodes).some(node => node.nodeType === Node.TEXT_NODE && normalizeText(node.nodeValue));
    }
    return Array.from(record.addedNodes).some(node => {
      if (node.nodeType !== Node.ELEMENT_NODE) return false;
      const watchedSelectors = interactiveTitleSelector + ',' + supportingTitleSelector + ',' + premiumValueSelector
        + ',' + healthAutomaticTitleSelector + ',' + healthSupportingTitleSelector + ',' + healthPremiumValueSelector
        + ',[data-tac9-title-text],' + directTextContainerSelector + ',.primary-button,.secondary-button,.outline-button,.period-control > button';
      return node.matches(watchedSelectors) || Boolean(node.querySelector(watchedSelectors));
    });
  }

  const mutationObserver = new MutationObserver(records => {
    if (records.some(mutationNeedsRescan)) queueRescan();
  });
  const startObserver = () => {
    if (document.body) mutationObserver.observe(document.body, { childList: true, subtree: true });
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', startObserver, { once: true });
  else startObserver();

  const fontReady = document.fonts
    ? Promise.allSettled([document.fonts.load('900 italic 62px "TaC9 Display"'), document.fonts.ready]).then(() => {
        document.querySelectorAll('[data-tac9-title-text]').forEach(host => buildTitle(host, host.dataset.i18nTitleSource || host.dataset.tac9TitleValue, true));
        return true;
      })
    : Promise.resolve(false);

  global.TaC9TitleText = Object.freeze({ attachTarget, attachSuite, attachHealth, buildTitle, updateText, fontReady, rescan });
})(window);
