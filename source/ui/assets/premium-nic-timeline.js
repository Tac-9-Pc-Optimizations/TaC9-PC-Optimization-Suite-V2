(function (global) {
  'use strict';

  const valid = value => Number.isFinite(value) && value >= 0;
  const format = value => value.toLocaleString(undefined, {maximumFractionDigits:2});
  const time = second => Math.floor(second / 60) + ':' + String(second % 60).padStart(2, '0');
  const rows = value => Array.isArray(value) ? value : [];
  const cell = (value, unit) => valid(value) ? format(value) + unit : 'Unavailable';
  const rowLimit = 40;

  function tag(name, text, className) {
    const el = document.createElement(name);
    if (text != null) el.textContent = text;
    if (className) el.className = className;
    return el;
  }

  function epoch(stamp) {
    return typeof stamp === 'string' && /(?:Z|[+-]\d{2}:\d{2})$/i.test(stamp) ? Date.parse(stamp) : NaN;
  }

  function collect(network, hud) {
    const events = new Map();
    const duration = Math.min(network.durationSeconds, network.requestedSeconds);
    function secondAt(elapsed) {
      if (!valid(elapsed) || elapsed >= duration) return null;
      const second = Math.floor(elapsed);
      if (!events.has(second)) events.set(second, {second, signals:[], hud:[]});
      return events.get(second);
    }
    const paths = rows(network.paths);
    const gateway = paths.find(p => p?.id === 'gateway');
    const internet = paths.find(p => p?.id === 'internet');
    let previous = null;
    for (const row of rows(network.timeline)) {
      const event = secondAt(row?.seconds);
      if (!event) continue;
      event.network = row;
      event.traffic = previous && Math.floor(previous.seconds) + 1 === event.second &&
        row.seconds - previous.seconds <= 1.75 ? row : null;
      previous = row;
      for (const [path, name, value] of [[gateway,'Gateway',row.gatewayMs], [internet,'Internet reference',row.internetMs]]) {
        if (!path) continue;
        if (value === null && path.received > 0) event.signals.push(name + ' probe unanswered');
        else if (valid(value) && valid(path.spikeThresholdMs) && value >= path.spikeThresholdMs) event.signals.push(name + ' ping spike');
      }
      event.routeFlag = event.signals.length > 0;
    }
    const frames = network.frameTiming;
    if (frames?.status === 'measured') {
      for (const row of rows(frames.timeline)) {
        if (!Number.isInteger(row?.seconds) || !(row.frameCount > 0)) continue;
        const event = secondAt(row.seconds);
        if (!event) continue;
        event.frame = row;
        if (row.slowFrames > 0 && row.maxMs > 33) {
          event.frameFlag = true;
          event.signals.push('Game frame over 33 ms');
        }
      }
    }
    const offsetMs = epoch(hud?.startedAt) - epoch(network.startedAt);
    const hudRows = rows(hud?.samples);
    const aligned = [];
    if (Number.isFinite(offsetMs)) {
      for (const row of hudRows) {
        if (!valid(row?.seconds)) continue;
        const event = secondAt((offsetMs + Math.round(row.seconds * 1000)) / 1000);
        if (!event) continue;
        event.hud.push(row);
        aligned.push(row);
      }
    }
    const pings = aligned.map(row => row.latencyMs).filter(valid).sort((a,b) => a-b);
    const mid = Math.floor(pings.length / 2);
    const hudThreshold = pings.length >= 3 ? (pings[mid] + pings[Math.floor((pings.length-1)/2)]) / 2 + 25 : null;
    for (const event of events.values()) {
      const loss = event.hud.some(row => valid(row.lossPct) && row.lossPct > 0 && row.lossPct <= 100);
      const ping = hudThreshold != null && event.hud.some(row => valid(row.latencyMs) && row.latencyMs >= hudThreshold);
      if (loss) event.signals.push('Game HUD packet loss');
      if (ping) event.signals.push('Game HUD ping spike');
      event.hudFlag = loss || ping;
    }
    return {
      marked:[...events.values()].filter(event => event.signals.length).sort((a,b) => a.second-b.second),
      hudUnknown:hudRows.length > 0 && !aligned.length, coverage:events.size, gateway, internet, hudThreshold
    };
  }

  function describe(data) {
    const together = data.marked.filter(e => Number(!!e.frameFlag) + Number(!!e.routeFlag) + Number(!!e.hudFlag) >= 2);
    if (together.length) {
      const first = together[0], sources = [first.frameFlag && 'frame timing',first.routeFlag && 'route probes',first.hudFlag && 'the game HUD'].filter(Boolean);
      return 'At ' + time(first.second) + ', ' + new Intl.ListFormat('en').format(sources) + ' showed changes in the same second. Repeat the same scene to see whether that timing recurs.';
    }
    if (data.marked.some(e => e.frameFlag)) return 'Game frames exceeded 33 ms. Check the route and HUD readings beside those frames, then repeat the same scene to compare.';
    if (data.marked.some(e => e.hudFlag)) return 'The game HUD showed a change. Repeat in the same lobby and compare the HUD with the route probes at that time.';
    if (data.marked.length) return 'The route probes showed changes. Compare the gateway and internet reference at those times to see which responded.';
    return data.coverage ? 'The available readings showed no marked events in this recording.' : 'There were no timed readings to compare.';
  }

  function pathValue(path, row, field) {
    if (!path || !row) return 'Unavailable';
    return row[field] === null ? 'No reply' : cell(row[field], ' ms');
  }

  function readings(data) {
    const detail = tag('details',null,'nic-session-details');
    detail.append(tag('summary','Event readings (' + data.marked.length + (data.marked.length === 1 ? ' second)' : ' seconds)')));
    const wrap = tag('div',null,'nic-session-overflow');
    const table = tag('table',null,'nic-session-table');
    const header = table.createTHead().insertRow(), body = table.createTBody();
    for (const title of ['Elapsed','Observation','Gateway / internet reference','Game HUD','Game frames','Adapter receive / send']) {
      const th = tag('th',title); th.scope='col'; header.append(th);
    }
    function appendRow(e) {
      const tr = body.insertRow(), stamp = tag('th',time(e.second)); stamp.scope='row'; tr.append(stamp);
      tr.insertCell().textContent = e.signals.join(' · ');
      tr.insertCell().textContent = pathValue(data.gateway,e.network,'gatewayMs') + ' / ' + pathValue(data.internet,e.network,'internetMs');
      tr.insertCell().textContent = e.hud.map(row => {
        const metrics = [];
        if (valid(row.latencyMs)) metrics.push(format(row.latencyMs)+' ms ping');
        if (valid(row.lossPct) && row.lossPct <= 100) metrics.push(format(row.lossPct)+'% loss');
        if (valid(row.fps)) metrics.push(format(row.fps)+' FPS');
        if (valid(row.inputLatencyMs)) metrics.push(format(row.inputLatencyMs)+' ms input');
        return metrics.join(', ');
      }).filter(Boolean).join(' · ') || 'No reading';
      tr.insertCell().textContent = e.frame ? 'P95 '+cell(e.frame.p95Ms,' ms')+', max '+cell(e.frame.maxMs,' ms')+', '+e.frame.slowFrames+'/'+e.frame.frameCount+' over 33 ms' : 'No reading';
      tr.insertCell().textContent = cell(e.traffic?.rxMbps,' Mbps')+' / '+cell(e.traffic?.txMbps,' Mbps');
    }
    data.marked.slice(0,rowLimit).forEach(appendRow);
    const thresholds = [];
    for (const [path, name] of [[data.gateway,'Gateway'],[data.internet,'Internet reference']]) {
      if (valid(path?.spikeThresholdMs)) thresholds.push(name+' '+cell(path.spikeThresholdMs,' ms'));
    }
    if (valid(data.hudThreshold)) thresholds.push('game HUD '+cell(data.hudThreshold,' ms')+' (25 ms above its median)');
    if (thresholds.length) detail.append(tag('p','Ping spike thresholds for this run were '+thresholds.join(', ')+'.'));
    detail.append(tag('p','Times use the network recording clock. Adapter rates cover the interval ending at each network reading.'));
    if (data.marked.length > rowLimit) {
      const range = tag('p','Showing the first '+rowLimit+' of '+data.marked.length+' marked seconds.');
      const more = tag('button','Show all '+data.marked.length+' marked seconds','secondary-button');
      more.type='button';
      more.addEventListener('click',() => {
        data.marked.slice(rowLimit).forEach(appendRow);
        range.remove(); more.remove();
      },{once:true});
      detail.append(range,more);
    }
    wrap.append(table); detail.append(wrap); return detail;
  }

  function create(result) {
    const section = tag('section',null,'nic-session nic-timeline');
    const network = result?.network, hud = result?.hud;
    const long = network?.requestedSeconds === 300;
    if (!network || !valid(network.durationSeconds) || ![60,300].includes(network.requestedSeconds) ||
        (!long && !Number.isFinite(epoch(hud?.startedAt)))) {
      section.hidden=true; return section;
    }
    const data = collect(network,hud);
    section.setAttribute('aria-label','Session timeline');
    section.append(tag('h4','Session timeline'),tag('p',describe(data)));
    if (data.hudUnknown) section.append(tag('p','Game HUD readings could not be placed on the network clock.'));
    if (long && network.frameTiming?.status !== 'measured') {
      section.append(tag('p',network.frameTiming?.reason || 'Game frame timing was unavailable for this recording.'));
    }
    if (data.marked.length) section.append(readings(data));
    return section;
  }
  global.TaC9NicTimeline = { create };
})(window);
