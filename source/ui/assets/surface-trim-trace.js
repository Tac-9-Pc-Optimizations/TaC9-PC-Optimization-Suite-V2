(function (global) {
  'use strict';

  const svgNamespace = 'http://www.w3.org/2000/svg';
  const observers = new WeakMap();
  const pendingFrames = new WeakMap();
  let tracePhase = 0;

  function isNavigationTarget(target) {
    return Boolean(target.closest('.nav-button, .suite-nav-item, [data-nav-trace-trigger], [data-tac9-trace-host]'));
  }

  function directTrace(target) {
    return Array.from(target.children).find(child => child.classList && child.classList.contains('tac9-surface-trace')) || null;
  }

  function syncTrace(target, svg) {
    const bounds = target.getBoundingClientRect();
    const width = Math.max(0, bounds.width);
    const height = Math.max(0, bounds.height);
    if (width < 8 || height < 8) {
      target.removeAttribute('data-tac9-trace-ready');
      return false;
    }

    const targetStyle = global.getComputedStyle(target);
    const borderWidths = [
      targetStyle.borderTopWidth,
      targetStyle.borderRightWidth,
      targetStyle.borderBottomWidth,
      targetStyle.borderLeftWidth
    ].map(value => Number.parseFloat(value) || 0).filter(value => value > 0);
    const borderWidth = borderWidths.length ? Math.max(...borderWidths) : 1;
    const inset = Math.max(.5, Math.min(2, borderWidth / 2));
    const computedRadius = Number.parseFloat(targetStyle.borderTopLeftRadius) || 0;
    const radius = Math.max(0, Math.min(computedRadius - inset, (Math.min(width, height) - inset * 2) / 2));
    svg.setAttribute('viewBox', `0 0 ${width} ${height}`);
    svg.setAttribute('width', String(width));
    svg.setAttribute('height', String(height));
    svg.style.left = `${-(Number.parseFloat(targetStyle.borderLeftWidth) || 0)}px`;
    svg.style.top = `${-(Number.parseFloat(targetStyle.borderTopWidth) || 0)}px`;
    svg.style.right = 'auto';
    svg.style.bottom = 'auto';
    svg.style.width = `${width}px`;
    svg.style.height = `${height}px`;

    svg.querySelectorAll('rect').forEach(rect => {
      rect.setAttribute('x', String(inset));
      rect.setAttribute('y', String(inset));
      rect.setAttribute('width', String(Math.max(1, width - inset * 2)));
      rect.setAttribute('height', String(Math.max(1, height - inset * 2)));
      rect.setAttribute('rx', String(radius));
      rect.setAttribute('ry', String(radius));

      const rectWidth = Math.max(1, width - inset * 2);
      const rectHeight = Math.max(1, height - inset * 2);
      let length = 2 * (rectWidth + rectHeight - 4 * radius) + 2 * Math.PI * radius;
      try {
        const measured = rect.getTotalLength();
        if (Number.isFinite(measured) && measured > 0) length = measured;
      } catch (_) {}
      const circuit = length / 3;
      const isTrail = rect.classList.contains('trace-blue-trail') || rect.classList.contains('trace-gold-trail');
      const isGold = rect.classList.contains('trace-gold-trail') || rect.classList.contains('trace-gold-core');
      const compact = height <= 72;
      const medium = height <= 150;
      const maximumDash = isTrail ? (compact ? 20 : medium ? 30 : 72) : (compact ? 7 : medium ? 10 : 18);
      const dashFraction = isTrail ? .052 : .017;
      const dashLength = Math.max(isTrail ? 12 : 4, Math.min(length * dashFraction, circuit * .34, maximumDash));
      const targetPhase = (Number.parseInt(target.dataset.tac9TracePhase || '0', 10) % 6) / 6;
      const bluePhase = -(circuit * targetPhase);
      const phase = isGold ? bluePhase - (circuit / 2) : bluePhase;
      rect.style.strokeDasharray = `${dashLength}px ${circuit - dashLength}px`;
      rect.style.setProperty('--tac9-surface-trace-start', `${phase}px`);
      rect.style.setProperty('--tac9-surface-trace-end', `${phase - length}px`);
    });
    target.setAttribute('data-tac9-trace-ready', '');
    return true;
  }

  function scheduleSync(target, svg) {
    const pending = pendingFrames.get(target);
    if (pending) global.cancelAnimationFrame(pending);
    pendingFrames.set(target, global.requestAnimationFrame(() => {
      pendingFrames.delete(target);
      syncTrace(target, svg);
    }));
  }

  function wirePressState(target) {
    if (target.dataset.tac9TraceWired === 'true') return;
    target.dataset.tac9TraceWired = 'true';
    let pressStarted = 0;
    let pressTimer = 0;
    let reboundTimer = 0;

    const beginPress = () => {
      global.clearTimeout(pressTimer);
      global.clearTimeout(reboundTimer);
      target.classList.remove('tac9-trace-rebound');
      pressStarted = global.performance.now();
      target.classList.add('tac9-trace-pressing');
    };

    const endPress = allowRebound => {
      const remaining = Math.max(0, 65 - (global.performance.now() - pressStarted));
      global.clearTimeout(pressTimer);
      pressTimer = global.setTimeout(() => {
        target.classList.remove('tac9-trace-pressing');
        if (!allowRebound) {
          target.classList.remove('tac9-trace-rebound');
          return;
        }
        target.classList.add('tac9-trace-rebound');
        global.clearTimeout(reboundTimer);
        reboundTimer = global.setTimeout(() => target.classList.remove('tac9-trace-rebound'), 230);
      }, remaining);
    };

    target.addEventListener('pointerdown', beginPress);
    target.addEventListener('pointerup', () => endPress(target.matches(':hover')));
    target.addEventListener('pointercancel', () => endPress(false));
    target.addEventListener('pointerleave', () => {
      if (target.classList.contains('tac9-trace-pressing')) endPress(false);
      else target.classList.remove('tac9-trace-rebound');
    });
    target.addEventListener('keydown', event => {
      if ((event.key === 'Enter' || event.key === ' ') && !event.repeat) beginPress();
    });
    target.addEventListener('keyup', event => {
      if (event.key === 'Enter' || event.key === ' ') endPress(true);
    });
    target.addEventListener('blur', () => endPress(false));
  }

  function attachTarget(target) {
    if (!(target instanceof global.Element)) return null;
    if (isNavigationTarget(target)) return null;
    let svg = directTrace(target);
    if (!svg) {
      target.classList.add('tac9-surface-trace-target');
      if (!target.dataset.tac9TracePhase) {
        target.dataset.tac9TracePhase = String(tracePhase % 6);
        tracePhase += 1;
      }
      svg = document.createElementNS(svgNamespace, 'svg');
      svg.classList.add('tac9-surface-trace');
      svg.setAttribute('aria-hidden', 'true');
      svg.setAttribute('focusable', 'false');
      svg.setAttribute('preserveAspectRatio', 'none');

      [
        ['trace-trail', 'trace-blue-trail'],
        ['trace-core', 'trace-blue-core'],
        ['trace-gold-trail'],
        ['trace-gold-core']
      ].forEach(classNames => {
        const rect = document.createElementNS(svgNamespace, 'rect');
        rect.classList.add(...classNames);
        svg.append(rect);
      });
      target.append(svg);
      wirePressState(target);
    }

    scheduleSync(target, svg);
    if ('ResizeObserver' in global && !observers.has(target)) {
      const observer = new ResizeObserver(() => scheduleSync(target, svg));
      observer.observe(target);
      observers.set(target, observer);
    }
    return svg;
  }

  function attach(root) {
    const scope = root && root.querySelectorAll ? root : document;
    const targets = Array.from(scope.querySelectorAll('[data-tac9-surface-trace]'));
    if (scope.matches && scope.matches('[data-tac9-surface-trace]')) targets.unshift(scope);
    return targets.map(attachTarget).filter(Boolean);
  }

  function refresh(root) {
    const scope = root && root.querySelectorAll ? root : document;
    const targets = Array.from(scope.querySelectorAll('.tac9-surface-trace-target'));
    if (scope.matches && scope.matches('.tac9-surface-trace-target')) targets.unshift(scope);
    targets.forEach(target => {
      const svg = directTrace(target);
      if (svg) scheduleSync(target, svg);
    });
    return targets.length;
  }

  global.TaC9SurfaceTrace = Object.freeze({ attach, attachTarget, syncTrace, refresh });
})(window);
